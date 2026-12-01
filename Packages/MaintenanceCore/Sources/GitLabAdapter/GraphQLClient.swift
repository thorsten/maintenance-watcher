import Foundation
import MaintenanceCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Supplies the token for a request. The adapter never stores it and never puts it into an error or a log.
public typealias TokenProvider = @Sendable () async throws -> String

/// Sends GraphQL queries to one GitLab host and maps every failure to `AdapterError`.
///
/// GraphQL is read with HTTP POST; that is the only method this type uses, and only against the
/// GraphQL endpoint. The documents it sends come from `Queries` and are all queries.
actor GraphQLClient {
    private let endpoint: URL?
    private let tokenProvider: TokenProvider
    private let session: URLSession
    private let now: @Sendable () -> Date
    /// GitLab's `Time` values are ISO 8601 without fractions, for example `2026-11-25T22:06:42Z`.
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private(set) var requestCount = 0
    /// After a rate-limit answer no request is sent before this time.
    private var blockedUntil: Date?

    /// The most requests that are in flight at once. Every part of a refresh sends through this client,
    /// so the bound holds for all of them together.
    private let maxConcurrentRequests: Int
    private var inFlight = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(
        host: String,
        tokenProvider: @escaping TokenProvider,
        session: URLSession,
        maxConcurrentRequests: Int = 6,
        now: @escaping @Sendable () -> Date
    ) {
        self.maxConcurrentRequests = max(maxConcurrentRequests, 1)
        endpoint = GraphQLClient.endpoint(forHost: host)
        self.tokenProvider = tokenProvider
        self.session = session
        self.now = now
    }

    /// GitLab serves GraphQL from `https://<host>/api/graphql`, on the default port and without a path prefix.
    static func endpoint(forHost host: String) -> URL? {
        let allowed = host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
        guard !host.isEmpty, allowed else { return nil }
        return URL(string: "https://\(host)/api/graphql")
    }

    /// Runs one query. `partialErrors` holds the messages of errors that came together with data.
    func run<Payload: Decodable & Sendable>(
        _ query: String,
        variables: [String: GraphQLValue] = [:],
        as type: Payload.Type = Payload.self
    ) async throws -> (payload: Payload, partialErrors: [String]) {
        if let blockedUntil, blockedUntil > now() {
            throw AdapterError.rateLimited(resetAt: blockedUntil)
        }
        let request = try await makeRequest(query: query, variables: variables)
        await acquireSlot()
        defer { releaseSlot() }
        // The wait may have been long enough for another request to be told to back off.
        if let blockedUntil, blockedUntil > now() {
            throw AdapterError.rateLimited(resetAt: blockedUntil)
        }
        let (data, http) = try await send(request)
        try check(status: http)
        return try decode(data)
    }

    private func acquireSlot() async {
        guard inFlight >= maxConcurrentRequests else {
            inFlight += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Hands the slot to the request that waited longest, or frees it.
    private func releaseSlot() {
        if waiting.isEmpty {
            inFlight -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }

    func makeRequest(query: String, variables: [String: GraphQLValue]) async throws -> URLRequest {
        guard let endpoint else { throw AdapterError.unexpected("The configured host is not a valid host name.") }
        let token: String
        do {
            token = try await tokenProvider()
        } catch {
            throw AdapterError.auth
        }
        guard !token.isEmpty else { throw AdapterError.auth }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        // All accounts share one session; a cookie one instance sets must not reach another account's request.
        request.httpShouldHandleCookies = false
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("MaintenanceWatcher", forHTTPHeaderField: "User-Agent")
        do {
            request.httpBody = try JSONEncoder().encode(GraphQLRequest(query: query, variables: variables))
        } catch {
            throw AdapterError.unexpected("The request could not be built.")
        }
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            requestCount += 1
            (data, response) = try await session.data(for: request, delegate: RedirectRefusal())
        } catch {
            // The underlying error can carry request details; it is not passed on.
            throw AdapterError.network
        }
        guard let http = response as? HTTPURLResponse else { throw AdapterError.network }
        return (data, http)
    }

    private func decode<Payload: Decodable & Sendable>(
        _ data: Data
    ) throws -> (payload: Payload, partialErrors: [String]) {
        let envelope: Envelope<Payload>
        do {
            envelope = try decoder.decode(Envelope<Payload>.self, from: data)
        } catch {
            if let errors = try? decoder.decode(Envelope<Unreadable>.self, from: data).errors, !errors.isEmpty {
                throw GraphQLClient.failure(for: errors)
            }
            throw AdapterError.unexpected("GitLab sent a response that could not be read.")
        }
        let errors = envelope.errors ?? []
        guard let payload = envelope.data else {
            throw GraphQLClient.failure(for: errors)
        }
        return (payload, errors.compactMap(\.message).map(GraphQLClient.shortened))
    }

    // MARK: Failures

    private struct Unreadable: Decodable, Sendable {}

    private func check(status http: HTTPURLResponse) throws {
        switch http.statusCode {
        case 200..<300:
            return
        case 401, 403:
            throw AdapterError.auth
        case 429:
            throw block(until: resetTime(of: http))
        case 502, 503, 504:
            throw AdapterError.network
        default:
            throw AdapterError.unexpected("GitLab answered with HTTP status \(http.statusCode).")
        }
    }

    /// The time a rate-limited answer asks us to wait for: `Retry-After` in seconds, else `RateLimit-Reset`
    /// as a Unix time, else a minute. Values that are not finite, negative or already past count as absent,
    /// and no wait is longer than an hour: a header must not block the account for good.
    private func resetTime(of http: HTTPURLResponse) -> Date {
        let current = now()
        let longest = current.addingTimeInterval(GraphQLClient.longestBackoff)
        if let seconds = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init),
            seconds.isFinite, seconds >= 0
        {
            return min(current.addingTimeInterval(seconds), longest)
        }
        if let epoch = http.value(forHTTPHeaderField: "RateLimit-Reset").flatMap(TimeInterval.init),
            epoch.isFinite, epoch > current.timeIntervalSince1970
        {
            return min(Date(timeIntervalSince1970: epoch), longest)
        }
        return current.addingTimeInterval(GraphQLClient.defaultBackoff)
    }

    private static func failure(for errors: [GraphQLError]) -> AdapterError {
        guard let message = errors.compactMap(\.message).first else {
            return .unexpected("GitLab sent a response without data.")
        }
        if message.contains("exceeds max complexity") {
            return .unexpected(tooComplexMessage)
        }
        return .unexpected(shortened(message))
    }

    /// The message of the error for a query above GitLab's complexity limit. The adapter recognises the error by it.
    static let tooComplexMessage = "GitLab refused the query as too complex."

    private func block(until resetAt: Date) -> AdapterError {
        blockedUntil = resetAt
        return .rateLimited(resetAt: resetAt)
    }

    private static let defaultBackoff: TimeInterval = 60
    private static let longestBackoff: TimeInterval = 3600

    /// Server messages are shown in one line of the UI.
    private static func shortened(_ message: String) -> String {
        let line = message.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.count > 200 ? String(line.prefix(200)) + "…" : line
    }
}

/// The token goes only to the configured host, so a redirect is never followed: the 3xx answer is the result.
final class RedirectRefusal: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    /// The request to send after a redirect: none, whatever the target.
    static func followUp(for redirect: URLRequest) -> URLRequest? { nil }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(RedirectRefusal.followUp(for: request))
    }
}

struct GraphQLRequest: Encodable {
    var query: String
    var variables: [String: GraphQLValue]
}

struct Envelope<Payload: Decodable & Sendable>: Decodable, Sendable {
    var data: Payload?
    var errors: [GraphQLError]?
}

struct GraphQLError: Decodable, Sendable {
    var message: String?
}

/// The variable types the adapter's queries use.
enum GraphQLValue: Encodable, Hashable {
    case string(String)
    case int(Int)
    case strings([String])
    case null

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .strings(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}
