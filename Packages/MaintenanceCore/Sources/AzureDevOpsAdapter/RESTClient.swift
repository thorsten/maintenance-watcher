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

    private(set) var requestCount = 0
    /// After a rate-limit answer no request is sent before this time.
    private var blockedUntil: Date?
    private var latestRateLimit: RateLimitStatus?

    /// The most requests that are in flight at once. Every part of a refresh sends through this client,
    /// so the bound holds for all of them together.
    private let maxConcurrentRequests: Int
    private var inFlight = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(
        organization: String,
        tokenProvider: @escaping TokenProvider,
        session: URLSession,
        maxConcurrentRequests: Int = 6,
        now: @escaping @Sendable () -> Date
    ) {
        self.maxConcurrentRequests = max(maxConcurrentRequests, 1)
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

    /// With `readsForbidden`, a 403 throws `ForbiddenError` instead of `.auth`.
    func get<Payload: Decodable & Sendable>(
        _ endpoint: Endpoint, as type: Payload.Type, readsForbidden: Bool = false
    ) async throws -> Payload {
        if let blockedUntil, blockedUntil > now() {
            throw AdapterError.rateLimited(resetAt: blockedUntil)
        }
        let request = try await makeRequest(for: endpoint)
        await acquireSlot()
        defer { releaseSlot() }
        // The wait may have been long enough for another request to be told to back off.
        if let blockedUntil, blockedUntil > now() {
            throw AdapterError.rateLimited(resetAt: blockedUntil)
        }
        let (data, http) = try await send(request)
        noteRateLimit(of: http)
        try check(status: http, readsForbidden: readsForbidden)
        do {
            return try decoder.decode(Payload.self, from: data)
        } catch {
            throw AdapterError.unexpected("Azure DevOps sent a response that could not be read.")
        }
    }

    /// The latest budget the service reported; nil until a rate limit header arrived.
    func rateLimit() -> RateLimitStatus? { latestRateLimit }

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
            requestCount += 1
            (data, response) = try await session.data(for: request, delegate: RedirectRefusal())
        } catch {
            // The underlying error can carry request details; it is not passed on.
            throw AdapterError.network
        }
        guard let http = response as? HTTPURLResponse else { throw AdapterError.network }
        return (data, http)
    }

    // MARK: Failures

    private static let notFoundMessage = "Azure DevOps: not found."

    /// Whether the error is the answer to a 404, so that a caller can tell a vanished pull request from a failure.
    static func isNotFound(_ error: AdapterError) -> Bool {
        if case .unexpected(let message) = error { return message.hasPrefix(notFoundMessage) }
        return false
    }

    private func check(status http: HTTPURLResponse, readsForbidden: Bool) throws {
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
            throw AdapterError.unexpected(
                "\(RESTClient.notFoundMessage) Check the organization name \"\(organization)\" and the project.")
        case 429:
            throw block(until: resetTime(of: http))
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
        let longest = current.addingTimeInterval(RESTClient.longestBackoff)
        if let seconds = retryAfter(of: http) {
            return min(current.addingTimeInterval(seconds), longest)
        }
        return current.addingTimeInterval(RESTClient.defaultBackoff)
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
            latestRateLimit = RateLimitStatus(
                limit: limit, remaining: remaining, resetAt: Date(timeIntervalSince1970: epoch))
        } else if let seconds = retryAfter(of: http) {
            let resetAt = min(
                current.addingTimeInterval(seconds), current.addingTimeInterval(RESTClient.longestBackoff))
            latestRateLimit = RateLimitStatus(
                limit: max(latestRateLimit?.limit ?? 0, 1), remaining: 0, resetAt: resetAt)
        }
    }

    private func block(until resetAt: Date) -> AdapterError {
        blockedUntil = resetAt
        return .rateLimited(resetAt: resetAt)
    }

    private static let defaultBackoff: TimeInterval = 60
    private static let longestBackoff: TimeInterval = 3600
}

extension String {
    fileprivate func leftPadded(to length: Int) -> String {
        count >= length ? self : String(repeating: "0", count: length - count) + self
    }
}

/// The token goes only to `dev.azure.com`, so a redirect is never followed: the 3xx answer is the result.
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
