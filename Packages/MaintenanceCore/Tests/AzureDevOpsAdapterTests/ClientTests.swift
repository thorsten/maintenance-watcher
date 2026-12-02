import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@Suite("Azure DevOps client")
struct ClientTests {
    private static let success = Stub.Answer.http(body: Data(#"{"name":"x"}"#.utf8))

    private func failure(_ answer: Stub.Answer, clock: TestClock = TestClock(recordingTime)) async -> AdapterError? {
        await failure(Stub([answer]), clock: clock)
    }

    private func failure(_ stub: Stub, clock: TestClock = TestClock(recordingTime)) async -> AdapterError? {
        let client = makeClient(stub, clock: clock)
        return await adapterError { try await client.get(endpoint("_apis", "projects"), as: Probe.self) }
    }

    // MARK: URL

    @Test("the URL is the organisation, the encoded segments and the query")
    func url() throws {
        let endpoint = Endpoint(
            path: ["My Project", "_apis", "git", "a/b"],
            query: [URLQueryItem(name: "api-version", value: "7.1")])

        let url = try #require(RESTClient.url(for: endpoint, organization: "contoso"))

        #expect(url.absoluteString == "https://dev.azure.com/contoso/My%20Project/_apis/git/a%2Fb?api-version=7.1")
    }

    @Test(
        "a segment stays one segment, whatever it contains",
        arguments: [
            ("50% done", "50%25%20done"), ("..", "%2E%2E"), (".", "%2E"), ("x?y#z", "x%3Fy%23z"),
            ("a\\b", "a%5Cb"), ("a b/c", "a%20b%2Fc"), ("ü", "%C3%BC"), ("a-b_c~d", "a-b_c~d"),
        ])
    func segmentEncoding(segment: String, encoded: String) throws {
        let endpoint = Endpoint(path: [segment], query: [URLQueryItem(name: "api-version", value: "7.1")])

        let url = try #require(RESTClient.url(for: endpoint, organization: "contoso"))

        #expect(url.absoluteString == "https://dev.azure.com/contoso/\(encoded)?api-version=7.1")
        #expect(url.host == "dev.azure.com")
        #expect(url.pathComponents.count == 3)  // "/", the organisation, the segment
    }

    @Test("the path component count is the organisation plus the segments, and the host is fixed")
    func shape() throws {
        let url = try #require(RESTClient.url(for: endpoint("p", "_apis", "git", "repositories"), organization: "a-b"))

        #expect(url.host == "dev.azure.com")
        #expect(url.scheme == "https")
        #expect(url.pathComponents.count == 1 + 1 + 4)
    }

    @Test("query names and values are encoded too")
    func queryEncoding() throws {
        let query = [URLQueryItem(name: "$top", value: "a&b=c d"), URLQueryItem(name: "api-version", value: "7.1")]

        let url = try #require(RESTClient.url(for: Endpoint(path: [], query: query), organization: "contoso"))

        #expect(url.absoluteString == "https://dev.azure.com/contoso?%24top=a%26b%3Dc%20d&api-version=7.1")
    }

    @Test("an invalid organisation has no URL")
    func invalidOrganizationURL() {
        #expect(RESTClient.url(for: endpoint("_apis"), organization: "a/b") == nil)
        #expect(RESTClient.url(for: endpoint("_apis"), organization: "") == nil)
    }

    @Test(
        "organisation names: letters, digits and inner hyphens, 1 to 50 characters",
        arguments: [
            ("contoso", true), ("a-b-1", true), ("A", true), (String(repeating: "a", count: 50), true),
            ("", false), ("-a", false), ("a-", false), ("a.b", false), ("a/b", false), ("a b", false),
            ("https://dev.azure.com/a", false), (String(repeating: "a", count: 51), false), ("\u{FC}ber", false),
        ])
    func organization(name: String, valid: Bool) {
        #expect(RESTClient.isValidOrganization(name) == valid)
    }

    // MARK: Request

    @Test("a request is a GET without body and cookies, with Basic authentication of the token")
    func requestShape() async throws {
        let stub = Stub([Self.success])
        let client = makeClient(stub)

        let result = try await client.get(endpoint("_apis", "projects"), as: Probe.self)

        #expect(result.name == "x")
        let request = try #require(stub.requests.first)
        #expect(stub.requests.count == 1)
        #expect(request.method == "GET")
        #expect(request.hasBody == false)
        #expect(request.url.absoluteString == "https://dev.azure.com/contoso/_apis/projects?api-version=7.1")
        let expected = "Basic " + Data(":\(stub.token)".utf8).base64EncodedString()
        #expect(request.authorization == expected)
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Cookie"] == nil)
        #expect(await client.requestCount == 1)
    }

    @Test("a request handles no cookies: accounts share one session")
    func noCookies() async throws {
        let client = makeClient(Stub([]))

        let request = try await client.makeRequest(for: endpoint("_apis", "projects"))

        #expect(request.httpShouldHandleCookies == false)
        #expect(request.httpBody == nil)
        #expect(request.httpBodyStream == nil)
        #expect(request.httpMethod == "GET" || request.httpMethod == nil)
    }

    @Test("an invalid organisation sends nothing")
    func invalidOrganization() async {
        let stub = Stub([Self.success])
        let client = makeClient(stub, organization: "a/b")

        let error = await adapterError { try await client.get(endpoint("_apis"), as: Probe.self) }

        #expect(error == .unexpected("The configured organization is not a valid Azure DevOps organization name."))
        #expect(stub.requests.isEmpty)
    }

    @Test("no token: an auth error, and nothing is sent")
    func noToken() async {
        struct NotLoggedIn: Error {}
        let stub = Stub([Self.success])
        let throwing = makeClient(stub, tokenProvider: { throw NotLoggedIn() })
        let empty = makeClient(stub, tokenProvider: { "" })

        #expect(await adapterError { try await throwing.get(endpoint("_apis"), as: Probe.self) } == .auth)
        #expect(await adapterError { try await empty.get(endpoint("_apis"), as: Probe.self) } == .auth)
        #expect(stub.requests.isEmpty)
    }

    // MARK: Status codes

    @Test("401 and 403 are auth errors", arguments: [401, 403])
    func authStatus(_ status: Int) async {
        #expect(await failure(.http(status: status, body: Data("nope".utf8))) == .auth)
    }

    @Test("a 203 with the sign-in page is an auth error")
    func signInPage() async throws {
        let body = try Fixture.data("sign-in", extension: "html")

        #expect(await failure(.http(status: 203, headers: ["Content-Type": "text/html"], body: body)) == .auth)
    }

    @Test("a redirect to the sign-in is an auth error, and it is not followed")
    func redirectToSignIn() async {
        let stub = Stub([
            .redirect(location: "https://login.microsoftonline.com/common/oauth2/authorize"), Self.success,
        ])

        #expect(await failure(stub) == .auth)
        #expect(stub.requests.count == 1)
        #expect(stub.requests.allSatisfy { $0.url.host == "dev.azure.com" })
    }

    @Test("a 429 waits for Retry-After, else for a minute; no wait is longer than an hour")
    func rateLimited() async {
        func limited(_ headers: [String: String]) async -> AdapterError? {
            await failure(.http(status: 429, headers: headers, body: Data()))
        }
        func after(_ seconds: TimeInterval) -> AdapterError {
            .rateLimited(resetAt: recordingTime.addingTimeInterval(seconds))
        }

        #expect(await limited(["Retry-After": "30"]) == after(30))
        #expect(await limited(["Retry-After": "99999"]) == after(3600))
        #expect(await limited([:]) == after(60))
        for value in ["inf", "-inf", "nan", "-5", "soon"] {
            #expect(await limited(["Retry-After": value]) == after(60), "Retry-After: \(value)")
        }
    }

    @Test("after a 429 nothing is sent until the time has come")
    func backsOff() async {
        let clock = TestClock(recordingTime)
        let stub = Stub([.http(status: 429, headers: ["Retry-After": "30"], body: Data()), Self.success])
        let client = makeClient(stub, clock: clock)
        let until = recordingTime.addingTimeInterval(30)

        #expect(
            await adapterError { try await client.get(endpoint("_apis"), as: Probe.self) }
                == .rateLimited(resetAt: until))
        clock.advance(by: 29)
        #expect(
            await adapterError { try await client.get(endpoint("_apis"), as: Probe.self) }
                == .rateLimited(resetAt: until))
        #expect(stub.requests.count == 1)

        clock.advance(by: 2)
        #expect(await adapterError { try await client.get(endpoint("_apis"), as: Probe.self) } == nil)
        #expect(stub.requests.count == 2)
    }

    @Test("404 names the organisation and says not found")
    func notFound() async throws {
        let error = try #require(await failure(.http(status: 404, body: Data("page".utf8))))

        guard case .unexpected(let text) = error else {
            Issue.record("Expected unexpected, got \(error)")
            return
        }
        #expect(text.contains("contoso"))
        #expect(text.contains("not found"))
        #expect(!text.contains("page"))
    }

    @Test("another status is unexpected and names only the status, not the body or the token")
    func otherStatus() async throws {
        let stub = Stub([.http(status: 500, body: Data("secret-body".utf8))])

        let error = try #require(await failure(stub))

        #expect(error == .unexpected("Azure DevOps answered with HTTP status 500."))
        let text = "\(error) \(String(reflecting: error))"
        #expect(!text.contains("secret-body"))
        #expect(!text.contains(testToken))
    }

    @Test("a gateway error is a network error", arguments: [502, 503, 504])
    func gateway(_ status: Int) async {
        #expect(await failure(.http(status: status, body: Data("<html>".utf8))) == .network)
    }

    @Test(
        "a request that fails on the way is a network error",
        arguments: [URLError.Code.notConnectedToInternet, .timedOut, .cannotFindHost, .networkConnectionLost]
    )
    func connectionFailure(_ code: URLError.Code) async {
        #expect(await failure(.failure(code)) == .network)
    }

    @Test("an answer that is not HTTP is a network error")
    func notHTTP() async {
        #expect(await failure(.notHTTP) == .network)
    }

    @Test("a body that is not the expected JSON cannot be read, and the error does not repeat it")
    func unreadable() async throws {
        let expected = AdapterError.unexpected("Azure DevOps sent a response that could not be read.")

        #expect(await failure(.http(body: Data("not json secret-body".utf8))) == expected)
        #expect(await failure(.http(body: Data(#"{"other":1}"#.utf8))) == expected)
    }

    // MARK: Redirects

    @Test("the delegate answers a redirect with no request at all")
    func delegateRefusesRedirect() throws {
        let url = try #require(URL(string: "https://dev.azure.com/contoso/_apis/projects"))
        let target = URLRequest(url: try #require(URL(string: "https://evil.example.org/x")))
        let response = try #require(
            HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: nil))
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: url)
        let captured = Captured()

        RedirectRefusal().urlSession(
            session, task: task, willPerformHTTPRedirection: response, newRequest: target,
            completionHandler: { captured.record($0) })

        #expect(captured.calls == 1)
        #expect(captured.last == nil)
    }

    // MARK: Rate limit

    @Test("the rate limit is nil until a header arrived, then the latest budget the service reported")
    func rateLimitHeaders() async throws {
        let reset = recordingTime.addingTimeInterval(300)
        let headers = [
            "X-RateLimit-Limit": "200", "X-RateLimit-Remaining": "40",
            "X-RateLimit-Reset": "\(Int(reset.timeIntervalSince1970))",
        ]
        let stub = Stub([Self.success, .http(headers: headers, body: Data(#"{"name":"x"}"#.utf8))])
        let client = makeClient(stub)

        _ = try await client.get(endpoint("_apis"), as: Probe.self)
        #expect(await client.rateLimit() == nil)

        _ = try await client.get(endpoint("_apis"), as: Probe.self)
        #expect(await client.rateLimit() == RateLimitStatus(limit: 200, remaining: 40, resetAt: reset))
    }

    @Test("a Retry-After on a success is a budget of zero until then, and nothing waits")
    func retryAfterOnSuccess() async throws {
        let clock = TestClock(recordingTime)
        let stub = Stub([.http(headers: ["Retry-After": "20"], body: Data(#"{"name":"x"}"#.utf8))])
        let client = makeClient(stub, clock: clock)

        let result = try await client.get(endpoint("_apis"), as: Probe.self)

        #expect(result.name == "x")
        #expect(clock.now == recordingTime)
        let status = try #require(await client.rateLimit())
        #expect(status.remaining == 0)
        #expect(status.isLow)
        #expect(status.resetAt == recordingTime.addingTimeInterval(20))
    }

    // MARK: Concurrency

    @Test("never more requests in flight than the limit")
    func concurrencyLimit() async throws {
        let stub = Stub(Array(repeating: Self.success, count: 5), delay: 0.02)
        let client = makeClient(stub, maxConcurrentRequests: 2)

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<5 {
                group.addTask { _ = try await client.get(endpoint("_apis"), as: Probe.self) }
            }
            try await group.waitForAll()
        }

        #expect(stub.requests.count == 5)
        #expect(stub.maxActive == 2)
    }
}

/// What a redirect completion handler was called with.
private final class Captured: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [URLRequest?] = []

    func record(_ request: URLRequest?) { lock.withLock { requests.append(request) } }
    var calls: Int { lock.withLock { requests.count } }
    var last: URLRequest? { lock.withLock { requests.last ?? nil } }
}
