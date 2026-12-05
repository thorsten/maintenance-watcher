import AdapterSupport
import Foundation
import MaintenanceCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Supplies the token for a request. The adapter never stores it and never puts it into an error or a log.
public typealias TokenProvider = @Sendable () async throws -> String

/// Reads from `dev.azure.com` and maps every failure to `AdapterError`.
///
/// Every request is a GET built from an `Endpoint`, which has no method and no body, so this type cannot
/// write. It is the only place in the target that sends a request.
actor RESTClient {
    static let host = "dev.azure.com"

    private let organization: String
    private let tokenProvider: TokenProvider
    private let session: URLSession
    private let now: @Sendable () -> Date
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(AzureDate.decode)
        return decoder
    }()

    private var latestRateLimit: RateLimitStatus?

    /// Bounds the requests in flight and remembers a rate-limit block. Every part of a refresh sends through
    /// this client, so the bound holds for all of them together.
    private let gate: RequestGate

    init(
        organization: String,
        tokenProvider: @escaping TokenProvider,
        session: URLSession,
        maxConcurrentRequests: Int = 6,
        now: @escaping @Sendable () -> Date
    ) {
        gate = RequestGate(maxConcurrentRequests: maxConcurrentRequests, now: now)
        self.organization = organization
        self.tokenProvider = tokenProvider
        self.session = session
        self.now = now
    }

    // MARK: URL

    /// Letters, digits, hyphens; no hyphen first or last; 1 to 50 characters.
    static func isValidOrganization(_ name: String) -> Bool {
        guard (1...50).contains(name.count), name.first != "-", name.last != "-" else { return false }
        return name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    /// `https://dev.azure.com/<organisation>/<segments>?<query>`; nil for an invalid organisation.
    static func url(for endpoint: Endpoint, organization: String) -> URL? {
        guard isValidOrganization(organization) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.percentEncodedPath = ([organization] + endpoint.path).map { "/" + encode($0, keeping: segmentSafe) }
            .joined()
        if !endpoint.query.isEmpty {
            components.percentEncodedQuery = endpoint.query.map { item in
                let name = encode(item.name, keeping: querySafe)
                guard let value = item.value else { return name }
                return name + "=" + encode(value, keeping: querySafe)
            }.joined(separator: "&")
        }
        return components.url
    }

    /// A segment keeps unreserved characters only, and not even the dot: `..` must stay a name.
    private static let segmentSafe = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_~".utf8)
    private static let querySafe = segmentSafe.union(".".utf8)

    private static func encode(_ text: String, keeping safe: Set<UInt8>) -> String {
        var result = ""
        for byte in text.utf8 {
            if safe.contains(byte) {
                result.append(Character(UnicodeScalar(byte)))
            } else {
                result += "%" + String(byte, radix: 16, uppercase: true).leftPadded(to: 2)
            }
        }
        return result
    }

    // MARK: Requests

    /// A 403: the token is accepted but may not read this. Only `get(_:as:readsForbidden:)` throws it, and only
    /// when the caller asked, so that a refresh can tell it from a rejected token (401, 203, a redirect).
    struct ForbiddenError: Error, Sendable {}

    /// A 404 for a caller that tolerates it. `reported` is what a refresh reports when it has to end on it.
    /// Like `ForbiddenError` it is thrown only when the caller asked; every other caller gets `reported` itself.
    struct NotFoundError: Error, Sendable {
        let reported: AdapterError
    }

    /// With `readsForbidden`, a 403 throws `ForbiddenError` instead of `.auth`, and a 404 `NotFoundError`
    /// instead of `.unexpected`: the caller tells them by their type.
    func get<Payload: Decodable & Sendable>(
        _ endpoint: Endpoint, as type: Payload.Type, readsForbidden: Bool = false
    ) async throws -> Payload {
        try await gate.checkOpen()
        let request = try await makeRequest(for: endpoint)
        return try await gate.withSlot {
            let (data, http) = try await send(request)
            await noteRateLimit(of: http)
            try await check(status: http, readsForbidden: readsForbidden)
            do {
                return try decoder.decode(Payload.self, from: data)
            } catch {
                throw AdapterError.unexpected("Azure DevOps sent a response that could not be read.")
            }
        }
    }

    /// The latest budget the service reported; nil until a rate limit header arrived.
    func rateLimit() -> RateLimitStatus? { latestRateLimit }

    func makeRequest(for endpoint: Endpoint) async throws -> URLRequest {
        guard let url = RESTClient.url(for: endpoint, organization: organization) else {
            throw AdapterError.unexpected("The configured organization is not a valid Azure DevOps organization name.")
        }
        let token: String
        do {
            token = try await tokenProvider()
        } catch {
            throw AdapterError.auth
        }
        guard !token.isEmpty else { throw AdapterError.auth }

        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        // All accounts share one session; a cookie one instance sets must not reach another account's request.
        request.httpShouldHandleCookies = false
        let credential = Data(":\(token)".utf8).base64EncodedString()
        request.setValue("Basic \(credential)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("MaintenanceWatcher", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            RequestTally.note()
            (data, response) = try await session.data(for: request, delegate: RedirectRefusal())
        } catch {
            // The underlying error can carry request details; it is not passed on.
            throw AdapterError.network
        }
        guard let http = response as? HTTPURLResponse else { throw AdapterError.network }
        return (data, http)
    }

    // MARK: Failures

    private func check(status http: HTTPURLResponse, readsForbidden: Bool) async throws {
        switch http.statusCode {
        case 203:
            // Documented or assumed, not observed: a request without a valid credential may get the sign-in page with
            // this status (the owner's placeholder run answered 302; see docs/AZURE-DEVOPS-REQUESTS.md).
            throw AdapterError.auth
        case 200..<300:
            return
        case 300..<400:
            // A redirect is not followed; assumed to lead to the sign-in (the owner's placeholder run answered 302).
            throw AdapterError.auth
        case 403 where readsForbidden:
            throw ForbiddenError()
        case 401, 403:
            throw AdapterError.auth
        case 404:
            let reported = AdapterError.unexpected(
                "Azure DevOps: not found. Check the organization name \"\(organization)\" and the project.")
            if readsForbidden { throw NotFoundError(reported: reported) }
            throw reported
        case 429:
            throw await gate.block(until: resetTime(of: http))
        case 502, 503, 504:
            throw AdapterError.network
        default:
            throw AdapterError.unexpected("Azure DevOps answered with HTTP status \(http.statusCode).")
        }
    }

    /// The time a rate-limited answer asks us to wait for: `Retry-After` in seconds, else a minute. A value
    /// that is not finite or is negative counts as absent, and no wait is longer than an hour: a header must
    /// not block the account for good.
    private func resetTime(of http: HTTPURLResponse) -> Date {
        let current = now()
        let longest = current.addingTimeInterval(RequestGate.longestBackoff)
        if let seconds = retryAfter(of: http) {
            return min(current.addingTimeInterval(seconds), longest)
        }
        return current.addingTimeInterval(RequestGate.defaultBackoff)
    }

    private func retryAfter(of http: HTTPURLResponse) -> TimeInterval? {
        guard let seconds = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init),
            seconds.isFinite, seconds >= 0
        else { return nil }
        return seconds
    }

    /// Remembers the budget the service reports in `X-RateLimit-*`, or, when only `Retry-After` came, a budget
    /// of zero until then (of a limit of at least 1, so that it counts as low and the
    /// scheduler waits). Nothing waits here: the next request decides what to do with it.
    private func noteRateLimit(of http: HTTPURLResponse) {
        let current = now()
        if let limit = http.value(forHTTPHeaderField: "X-RateLimit-Limit").flatMap(Int.init),
            let remaining = http.value(forHTTPHeaderField: "X-RateLimit-Remaining").flatMap(Int.init),
            let epoch = http.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(TimeInterval.init),
            epoch.isFinite
        {
            // The header must not hand on a time nothing can wait for.
            let resetAt = min(
                Date(timeIntervalSince1970: epoch), current.addingTimeInterval(RequestGate.longestBackoff))
            latestRateLimit = RateLimitStatus(limit: limit, remaining: remaining, resetAt: resetAt)
        } else if let seconds = retryAfter(of: http) {
            let resetAt = min(
                current.addingTimeInterval(seconds), current.addingTimeInterval(RequestGate.longestBackoff))
            latestRateLimit = RateLimitStatus(
                limit: max(latestRateLimit?.limit ?? 0, 1), remaining: 0, resetAt: resetAt)
        }
    }
}

extension String {
    fileprivate func leftPadded(to length: Int) -> String {
        count >= length ? self : String(repeating: "0", count: length - count) + self
    }
}
