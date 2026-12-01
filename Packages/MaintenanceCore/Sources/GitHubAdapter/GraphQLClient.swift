import Foundation
import MaintenanceCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Supplies the token for a request. The adapter never stores it and never puts it into an error or a log.
public typealias TokenProvider = @Sendable () async throws -> String

/// Sends GraphQL queries to one GitHub host and maps every failure to `AdapterError`.
///
/// GraphQL is read with HTTP POST; that is the only method this type uses, and only against the
/// GraphQL endpoint. The documents it sends come from `Queries` and are all queries.
actor GraphQLClient {
    private let endpoint: URL?
    private let tokenProvider: TokenProvider
    private let session: URLSession
    private let now: @Sendable () -> Date
    private let decoder: JSONDecoder

    private(set) var rateLimit: RateLimitStatus?
    private(set) var requestCount = 0
    private(set) var tokenScopes: [String]?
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
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
    }

    /// `github.com` is served from `api.github.com`; GitHub Enterprise Server from `<host>/api/graphql`.
    static func endpoint(forHost host: String) -> URL? {
        let allowed = host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
        guard !host.isEmpty, allowed else { return nil }
        let address =
            host.lowercased() == "github.com" ? "https://api.github.com/graphql" : "https://\(host)/api/graphql"
        return URL(string: address)
    }

    /// Runs one query. `partialErrors` holds the messages of errors that came together with data.
    func run<Payload: Decodable & RateLimited & Sendable>(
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
        try check(status: http, body: data)
        return try decode(data, response: http)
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

    private func makeRequest(query: String, variables: [String: GraphQLValue]) async throws -> URLRequest {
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
        request.setValue("bearer \(token)", forHTTPHeaderField: "Authorization")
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
            (data, response) = try await session.data(for: request)
        } catch {
            // The underlying error can carry request details; it is not passed on.
            throw AdapterError.network
        }
        guard let http = response as? HTTPURLResponse else { throw AdapterError.network }
        if let scopes = http.value(forHTTPHeaderField: "X-OAuth-Scopes") {
            tokenScopes = scopes.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        return (data, http)
    }

    private func decode<Payload: Decodable & RateLimited & Sendable>(
        _ data: Data,
        response http: HTTPURLResponse
    ) throws -> (payload: Payload, partialErrors: [String]) {
        let envelope: Envelope<Payload>
        do {
            envelope = try decoder.decode(Envelope<Payload>.self, from: data)
        } catch {
            if let errors = try? decoder.decode(Envelope<Unreadable>.self, from: data).errors, !errors.isEmpty {
                throw failure(for: errors, response: http)
            }
            throw AdapterError.unexpected("GitHub sent a response that could not be read.")
        }
        let errors = envelope.errors ?? []
        guard let payload = envelope.data, !errors.contains(where: { $0.type == "RATE_LIMITED" }) else {
            throw failure(for: errors, response: http)
        }
        if let status = payload.rateLimit?.status {
            rateLimit = status
        }
        return (payload, errors.compactMap(\.message).map(GraphQLClient.shortened))
    }

    // MARK: Failures

    private struct Unreadable: Decodable, Sendable {}

    private func check(status http: HTTPURLResponse, body: Data) throws {
        switch http.statusCode {
        case 200..<300:
            return
        case 401:
            throw AdapterError.auth
        case 403, 429:
            if let resetAt = rateLimitReset(of: http, body: body) {
                throw block(until: resetAt)
            }
            // Forbidden without a rate limit: the token is not allowed to do this.
            throw AdapterError.auth
        case 502, 503, 504:
            throw AdapterError.network
        default:
            throw AdapterError.unexpected("GitHub answered with HTTP status \(http.statusCode).")
        }
    }

    /// The time a rate-limited answer asks us to wait for, or `nil` when the answer is not about rate limits.
    private func rateLimitReset(of http: HTTPURLResponse, body: Data) -> Date? {
        if let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init) {
            return now().addingTimeInterval(retryAfter)
        }
        if http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" {
            return headerReset(of: http) ?? now().addingTimeInterval(GraphQLClient.defaultBackoff)
        }
        let text = String(data: body.prefix(2000), encoding: .utf8)?.lowercased() ?? ""
        if http.statusCode == 429 || text.contains("rate limit") {
            return now().addingTimeInterval(GraphQLClient.defaultBackoff)
        }
        return nil
    }

    private func headerReset(of http: HTTPURLResponse) -> Date? {
        http.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(TimeInterval.init).map(
            Date.init(timeIntervalSince1970:))
    }

    private func failure(for errors: [GraphQLError], response http: HTTPURLResponse) -> AdapterError {
        if errors.contains(where: { $0.type == "RATE_LIMITED" }) {
            return block(
                until: headerReset(of: http) ?? rateLimit?.resetAt
                    ?? now().addingTimeInterval(GraphQLClient.defaultBackoff))
        }
        let message = errors.compactMap(\.message).first.map(GraphQLClient.shortened)
        return .unexpected(message ?? "GitHub sent a response without data.")
    }

    private func block(until resetAt: Date) -> AdapterError {
        blockedUntil = resetAt
        return .rateLimited(resetAt: resetAt)
    }

    private static let defaultBackoff: TimeInterval = 60

    /// Server messages are shown in one line of the UI.
    private static func shortened(_ message: String) -> String {
        let line = message.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.count > 200 ? String(line.prefix(200)) + "…" : line
    }
}

struct GraphQLRequest: Encodable {
    var query: String
    var variables: [String: GraphQLValue]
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
