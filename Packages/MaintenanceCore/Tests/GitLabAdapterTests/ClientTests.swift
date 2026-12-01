import Foundation
import MaintenanceCore
import Testing

@testable import GitLabAdapter

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@Suite("GitLab client")
struct ClientTests {
    private static let success = Stub.Answer.http(body: Data(#"{"data":{"name":"x"}}"#.utf8))

    private func failure(_ answer: Stub.Answer, clock: TestClock = TestClock(recordingTime)) async -> AdapterError? {
        await failure(Stub([answer]), clock: clock)
    }

    private func failure(_ stub: Stub, clock: TestClock = TestClock(recordingTime)) async -> AdapterError? {
        let client = makeClient(stub, clock: clock)
        return await adapterError { try await client.run("query Q { a }", as: Probe.self) }
    }

    // MARK: Endpoint and request

    @Test("the endpoint is https on the host; anything but a plain host name is refused")
    func endpoint() {
        #expect(
            GraphQLClient.endpoint(forHost: "gitlab.example.com")?.absoluteString
                == "https://gitlab.example.com/api/graphql")
        #expect(GraphQLClient.endpoint(forHost: "gitlab.example.com:8443") == nil)
        #expect(GraphQLClient.endpoint(forHost: "gitlab.example.com/gitlab") == nil)
        #expect(GraphQLClient.endpoint(forHost: "") == nil)
        #expect(GraphQLClient.endpoint(forHost: "g\u{EF}tlab.example.com") == nil)
    }

    @Test("a request is a POST with the bearer token, JSON headers and the query and variables as body")
    func requestShape() async throws {
        let stub = Stub([Self.success])
        let client = makeClient(stub)

        let result = try await client.run("query Q { a }", variables: ["after": .string("c1")], as: Probe.self)

        #expect(result.payload.name == "x")
        #expect(result.partialErrors.isEmpty)
        let request = try #require(stub.requests.first)
        #expect(stub.requests.count == 1)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://gitlab.example.com/api/graphql")
        #expect(request.authorization == "Bearer \(stub.token)")
        #expect(request.authorization?.hasPrefix("Bearer t0ken") == true)
        #expect(request.contentType == "application/json")
        #expect(request.query == "query Q { a }")
        #expect(request.variables["after"] as? String == "c1")
        #expect(await client.requestCount == 1)
    }

    @Test("a request handles no cookies: accounts on one host share no session state")
    func noCookies() async throws {
        let client = makeClient(Stub([]))

        let request = try await client.makeRequest(query: "query Q { a }", variables: [:])

        #expect(request.httpShouldHandleCookies == false)
    }

    @Test("an invalid host sends nothing")
    func invalidHost() async {
        let stub = Stub([Self.success])
        let client = makeClient(stub, host: "gitlab.example.com:8443")

        let error = await adapterError { try await client.run("query Q { a }", as: Probe.self) }

        #expect(error == .unexpected("The configured host is not a valid host name."))
        #expect(stub.requests.isEmpty)
    }

    @Test("no token: an auth error, and nothing is sent")
    func noToken() async {
        struct NotLoggedIn: Error {}
        let stub = Stub([Self.success])
        let throwing = makeClient(stub, tokenProvider: { throw NotLoggedIn() })
        let empty = makeClient(stub, tokenProvider: { "" })

        #expect(await adapterError { try await throwing.run("query Q { a }", as: Probe.self) } == .auth)
        #expect(await adapterError { try await empty.run("query Q { a }", as: Probe.self) } == .auth)
        #expect(stub.requests.isEmpty)
    }

    // MARK: Status codes

    @Test("401 and 403 are auth errors", arguments: [401, 403])
    func authStatus(_ status: Int) async {
        #expect(await failure(.http(status: status, body: Data(#"{"message":"nope"}"#.utf8))) == .auth)
    }

    @Test("a 429 waits for Retry-After, else for RateLimit-Reset, else for a minute")
    func rateLimited() async {
        let reset = recordingTime.addingTimeInterval(900)
        let retryAfter = Stub.Answer.http(status: 429, headers: ["Retry-After": "30"], body: Data())
        let epoch = Stub.Answer.http(
            status: 429, headers: ["RateLimit-Reset": "\(Int(reset.timeIntervalSince1970))"], body: Data())
        let neither = Stub.Answer.http(status: 429, body: Data())

        #expect(await failure(retryAfter) == .rateLimited(resetAt: recordingTime.addingTimeInterval(30)))
        #expect(await failure(epoch) == .rateLimited(resetAt: reset))
        #expect(await failure(neither) == .rateLimited(resetAt: recordingTime.addingTimeInterval(60)))
    }

    @Test("a nonsensical wait falls back to a minute; a very long one is capped at an hour")
    func implausibleWaits() async {
        func limited(_ headers: [String: String]) async -> AdapterError? {
            await failure(.http(status: 429, headers: headers, body: Data()))
        }
        let minute = AdapterError.rateLimited(resetAt: recordingTime.addingTimeInterval(60))
        let hour = AdapterError.rateLimited(resetAt: recordingTime.addingTimeInterval(3600))
        let past = "\(Int(recordingTime.timeIntervalSince1970) - 100)"

        for value in ["inf", "-inf", "nan", "-5"] {
            #expect(await limited(["Retry-After": value]) == minute, "Retry-After: \(value)")
        }
        #expect(await limited(["Retry-After": "99999999"]) == hour)
        #expect(await limited(["RateLimit-Reset": past]) == minute)
        #expect(await limited(["RateLimit-Reset": "inf"]) == minute)
        #expect(await limited(["RateLimit-Reset": "nan"]) == minute)
        #expect(await limited(["RateLimit-Reset": "99999999999"]) == hour)
        #expect(await limited(["Retry-After": "nan", "RateLimit-Reset": "99999999999"]) == hour)
    }

    @Test("after a 429 nothing is sent until the time has come")
    func backsOff() async {
        let clock = TestClock(recordingTime)
        let stub = Stub([.http(status: 429, headers: ["Retry-After": "30"], body: Data()), Self.success])
        let client = makeClient(stub, clock: clock)
        let until = recordingTime.addingTimeInterval(30)

        #expect(
            await adapterError { try await client.run("query Q { a }", as: Probe.self) } == .rateLimited(resetAt: until)
        )
        clock.advance(by: 29)
        #expect(
            await adapterError { try await client.run("query Q { a }", as: Probe.self) } == .rateLimited(resetAt: until)
        )
        #expect(stub.requests.count == 1)

        clock.advance(by: 2)
        #expect(await adapterError { try await client.run("query Q { a }", as: Probe.self) } == nil)
        #expect(stub.requests.count == 2)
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

    @Test("another status is unexpected and names only the status", arguments: [500, 302])
    func otherStatus(_ status: Int) async {
        #expect(
            await failure(.http(status: status, body: Data("secret page".utf8)))
                == .unexpected("GitLab answered with HTTP status \(status)."))
    }

    // MARK: Redirects

    @Test("a redirect policy follows nothing, to another host or to the same one")
    func noRedirectPolicy() throws {
        let elsewhere = URLRequest(url: try #require(URL(string: "https://evil.example.org/api/graphql")))
        let sameHost = URLRequest(url: try #require(URL(string: "https://gitlab.example.com/other")))

        #expect(RedirectRefusal.followUp(for: elsewhere) == nil)
        #expect(RedirectRefusal.followUp(for: sameHost) == nil)
    }

    @Test("the delegate answers a redirect with no request at all")
    func delegateRefusesRedirect() throws {
        let url = try #require(URL(string: "https://gitlab.example.com/api/graphql"))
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

    @Test(
        "a redirect is not followed: no second request leaves, and the 302 is the result",
        arguments: ["https://evil.example.org/api/graphql", "https://gitlab.example.com/other"]
    )
    func redirectNotFollowed(_ location: String) async {
        let stub = Stub([.redirect(location: location), Self.success])

        #expect(await failure(stub) == .unexpected("GitLab answered with HTTP status 302."))
        #expect(stub.requests.count == 1)
        #expect(stub.requests.allSatisfy { $0.url.host == "gitlab.example.com" })
    }

    // MARK: GraphQL errors

    @Test("a missing field is reported with GitLab's own message")
    func missingField() async throws {
        #expect(
            await failure(try Fixture.answer("error-missing-field"))
                == .unexpected("Field 'approvalsLeft' doesn't exist on type 'MergeRequest'"))
    }

    @Test("a long or multi-line message is cut to its first line and 200 characters")
    func longMessage() async {
        let long = String(repeating: "a", count: 300)
        let multiLine = "first line\nsecond line"

        #expect(await failure(errorAnswer(long)) == .unexpected(String(repeating: "a", count: 200) + "…"))
        #expect(await failure(errorAnswer(multiLine)) == .unexpected("first line"))
    }

    @Test("a query over the complexity limit has a fixed message")
    func complexity() async throws {
        #expect(
            await failure(try Fixture.answer("error-complexity"))
                == .unexpected("GitLab refused the query as too complex."))
    }

    @Test("errors that come with data are returned, shortened the same way")
    func partialErrors() async throws {
        let body = #"{"data":{"name":"x"},"errors":[{"message":"one\ntwo"},{"message":"three"}]}"#
        let client = makeClient(Stub([.http(body: Data(body.utf8))]))

        let result = try await client.run("query Q { a }", as: Probe.self)

        #expect(result.payload.name == "x")
        #expect(result.partialErrors == ["one", "three"])
    }

    @Test("a body that is not JSON, or has neither data nor errors, cannot be read")
    func unreadable() async {
        let expected = AdapterError.unexpected("GitLab sent a response that could not be read.")

        #expect(await failure(.http(body: Data("<html>".utf8))) == expected)
        #expect(await failure(.http(body: Data(#"{"data":{"other":1}}"#.utf8))) == expected)
        #expect(await failure(.http(body: Data("{}".utf8))) == .unexpected("GitLab sent a response without data."))
    }

    @Test("no error description contains the token or a part of the body beyond the first message")
    func noLeaks() async throws {
        let body = #"{"errors":[{"message":"first"},{"message":"SECRET-SECOND"}],"extra":"SECRET-BODY"}"#
        let answers: [Stub.Answer] = [
            .http(status: 401, body: Data("SECRET-BODY".utf8)),
            .http(status: 403, body: Data("SECRET-BODY".utf8)),
            .http(status: 429, body: Data("SECRET-BODY".utf8)),
            .http(status: 500, body: Data("SECRET-BODY".utf8)),
            .http(status: 502, body: Data("SECRET-BODY".utf8)),
            .http(status: 302, body: Data("SECRET-BODY".utf8)),
            .http(body: Data(body.utf8)),
            .http(body: Data("SECRET-BODY".utf8)),
            .failure(.timedOut),
            .notHTTP,
            try Fixture.answer("error-complexity"),
            try Fixture.answer("error-missing-field"),
        ]
        for answer in answers {
            let error = try #require(await failure(answer))
            let text = "\(error) \(String(reflecting: error))"
            #expect(!text.contains(testToken))
            #expect(!text.contains("SECRET"))
        }
    }

    // MARK: Concurrency

    @Test("never more requests in flight than the limit")
    func concurrencyLimit() async throws {
        let stub = Stub(Array(repeating: Self.success, count: 5), delay: 0.02)
        let client = makeClient(stub, maxConcurrentRequests: 2)

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<5 {
                group.addTask { _ = try await client.run("query Q { a }", as: Probe.self) }
            }
            try await group.waitForAll()
        }

        #expect(stub.requests.count == 5)
        #expect(stub.maxActive == 2)
    }

    private func errorAnswer(_ message: String) -> Stub.Answer {
        let body = try? JSONSerialization.data(withJSONObject: ["errors": [["message": message]]])
        return .http(body: body ?? Data())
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
