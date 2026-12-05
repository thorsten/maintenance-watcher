import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

@Suite("GitHub adapter: failures")
struct FailureTests {
    private let scope = Scope(owners: ["octocat"])

    private func refreshError(_ stub: Stub, clock: TestClock = TestClock(recordingTime)) async -> AdapterError? {
        let adapter = makeAdapter(stub, clock: clock)
        return await adapterError { try await adapter.listUpdatePullRequests(in: scope) }
    }

    // MARK: Token

    @Test("an expired or invalid token is an auth error")
    func expiredToken() async throws {
        let stub = Stub([try Fixture.answer("error-bad-credentials", status: 401)])

        #expect(await refreshError(stub) == .auth)
    }

    @Test("no token: nothing is sent")
    func noToken() async {
        struct NotLoggedIn: Error {}
        let stub = Stub([])
        let throwing = makeAdapter(stub, tokenProvider: { throw NotLoggedIn() })
        let empty = makeAdapter(stub, tokenProvider: { "" })

        #expect(await adapterError { try await throwing.checkAuth() } == .auth)
        #expect(await adapterError { try await empty.checkAuth() } == .auth)
        #expect(stub.requests.isEmpty)
    }

    @Test("forbidden without a rate limit is an auth error")
    func forbidden() async {
        let body = Data(#"{"message":"Resource not accessible by personal access token"}"#.utf8)

        #expect(await refreshError(Stub([.http(status: 403, body: body)])) == .auth)
    }

    // MARK: Redirects and cookies

    // MARK: Rate limits

    @Test("a GraphQL rate-limit answer backs off until the reset time, without sending anything")
    func rateLimited() async throws {
        let clock = TestClock(recordingTime)
        let reset = recordingTime.addingTimeInterval(900)
        let headers = ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "\(Int(reset.timeIntervalSince1970))"]
        let stub = Stub([
            try Fixture.answer("error-rate-limited", headers: headers), try Fixture.answer("candidates-empty"),
        ])
        let adapter = makeAdapter(stub, clock: clock)

        #expect(
            await adapterError { try await adapter.listUpdatePullRequests(in: scope) } == .rateLimited(resetAt: reset))
        #expect(stub.requests.count == 1)

        // Still blocked: the same error, and no request leaves.
        clock.advance(by: 600)
        #expect(
            await adapterError { try await adapter.listUpdatePullRequests(in: scope) } == .rateLimited(resetAt: reset))
        #expect(await adapterError { try await adapter.checkAuth() } == .rateLimited(resetAt: reset))
        #expect(stub.requests.count == 1)

        // After the reset the next refresh goes through.
        clock.advance(by: 301)
        #expect(try await adapter.listUpdatePullRequests(in: scope).isEmpty)
        #expect(stub.requests.count == 2)
    }

    @Test("a secondary rate limit waits for the time GitHub asks for")
    func secondaryRateLimit() async throws {
        let stub = Stub([try Fixture.answer("error-secondary-rate-limit", status: 403, headers: ["Retry-After": "120"])]
        )

        #expect(await refreshError(stub) == .rateLimited(resetAt: recordingTime.addingTimeInterval(120)))
    }

    @Test("a primary rate limit over HTTP uses the reset header")
    func primaryRateLimit() async throws {
        let reset = recordingTime.addingTimeInterval(1800)
        let headers = ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "\(Int(reset.timeIntervalSince1970))"]
        let stub = Stub([
            .http(status: 403, headers: headers, body: Data(#"{"message":"API rate limit exceeded"}"#.utf8))
        ])

        #expect(await refreshError(stub) == .rateLimited(resetAt: reset))
    }

    @Test("a rate limit without any timing backs off for a minute")
    func rateLimitWithoutTiming() async throws {
        let stub = Stub([try Fixture.answer("error-rate-limited"), .http(status: 429, body: Data())])
        let clock = TestClock(recordingTime)

        #expect(await refreshError(stub, clock: clock) == .rateLimited(resetAt: recordingTime.addingTimeInterval(60)))
        #expect(await refreshError(stub, clock: clock) == .rateLimited(resetAt: recordingTime.addingTimeInterval(60)))
    }

    @Test("a rate limit in the middle of a refresh fails the refresh")
    func rateLimitedMidRefresh() async throws {
        // The search succeeds; the details request is turned away.
        let stub = Stub([
            try Fixture.answer("candidates-page-3"),
            .to(.details, try Fixture.answer("error-rate-limited")),
            try Fixture.answer("alerts-none"),
        ])

        guard case .rateLimited = await refreshError(stub) else {
            Issue.record("Expected a rate-limit error")
            return
        }
    }

    // MARK: Network

    @Test(
        "a request that fails on the way is a network error",
        arguments: [URLError.Code.notConnectedToInternet, .timedOut, .cannotFindHost, .networkConnectionLost]
    )
    func networkFailure(_ code: URLError.Code) async {
        #expect(await refreshError(Stub([.failure(code), .failure(code)])) == .network)
    }

    @Test("a gateway error is a network error; another status is unexpected", arguments: [502, 503, 504])
    func gatewayError(_ status: Int) async {
        let answer = Stub.Answer.http(status: status, body: Data("<html>".utf8))

        #expect(await refreshError(Stub([answer, answer])) == .network)
    }

    @Test("a search page that fails on the way is tried once more, with half the page size")
    func retriesWithSmallerPage() async throws {
        let stub = Stub([
            .http(status: 504, body: Data("<html>".utf8)),
            try Fixture.answer("candidates-page-3"),
            try Fixture.answer("details"),
            try Fixture.answer("alerts-none"),
        ])
        let limits = GitHubAdapter.Limits(searchPageSize: 50, maxConcurrentRequests: 1)

        let updates = try await makeAdapter(stub, limits: limits).listUpdatePullRequests(in: scope)

        #expect(updates.count == 14)
        #expect(stub.requests.prefix(2).map { $0.variables["first"] as? Int } == [50, 25])
        #expect(stub.requests.prefix(2).map { $0.variables["after"] is NSNull } == [true, true])
    }

    @Test("a details request that fails on the way is tried once more")
    func retriesDetails() async throws {
        let stub = Stub([
            try Fixture.answer("candidates-page-3"),
            .to(.details, .failure(.networkConnectionLost)),
            try Fixture.answer("details"),
            try Fixture.answer("alerts-none"),
        ])

        #expect(try await makeAdapter(stub).listUpdatePullRequests(in: scope).count == 14)
        #expect(stub.detailRequests.count == 2)
        #expect(stub.detailRequests.first?.ids == stub.detailRequests.last?.ids)
    }

    @Test("when the second try fails too, the refresh fails")
    func retriesOnlyOnce() async {
        let stub = Stub([.failure(.timedOut), .failure(.timedOut), .failure(.timedOut)])

        #expect(await refreshError(stub) == .network)
        #expect(stub.requests.count == 2)
    }

    @Test("an unknown status is reported with its number")
    func unknownStatus() async {
        let error = await refreshError(Stub([.http(status: 418, body: Data())]))

        #expect(error == .unexpected("GitHub answered with HTTP status 418."))
    }

    // MARK: Malformed data

    @Test("a body that is not JSON is unexpected", arguments: ["", "<html>Bad gateway</html>", "{", "[]", "null"])
    func notJSON(_ body: String) async {
        let error = await refreshError(Stub([.http(body: Data(body.utf8))]))

        guard case .unexpected = error else {
            Issue.record("Expected .unexpected, got \(String(describing: error))")
            return
        }
    }

    @Test("an answer without data reports GitHub's first message, shortened to one line")
    func errorsWithoutData() async throws {
        let error = await refreshError(Stub([try Fixture.answer("error-without-data")]))

        #expect(error == .unexpected("Something went wrong while executing your query."))
    }

    @Test("data of the wrong shape is unexpected")
    func wrongShape() async {
        let body = Data(#"{"data":{"search":{"nodes":"none"}}}"#.utf8)

        #expect(
            await refreshError(Stub([.http(body: body)]))
                == .unexpected("GitHub sent a response that could not be read."))
    }

    @Test("a malformed search result is skipped; the rest of the page is kept")
    func malformedCandidate() async throws {
        let page = try Fixture.candidatesPage(3) { nodes in
            nodes[0].removeValue(forKey: "id")
            nodes[1]["headRefName"] = 7
            nodes.append([:])
        }
        let stub = Stub([page, try Fixture.answer("details"), try Fixture.answer("alerts-none")])
        let adapter = makeAdapter(stub)

        _ = try await adapter.listUpdatePullRequests(in: scope)

        #expect(stub.detailRequests.first?.ids?.count == 2)
        #expect(await adapter.lastDiagnostics()?.skippedPullRequests == 3)
    }

    @Test("one malformed pull request is skipped; the others are kept")
    func malformedDetails() async throws {
        let details = try Fixture.details { nodes in
            func edited(_ index: Int, _ change: (inout [String: Any]) -> Void) {
                var node = nodes[index] as? [String: Any] ?? [:]
                change(&node)
                nodes[index] = node
            }
            edited(0) { $0["number"] = "four hundred fifty-eight" }
            edited(1) { $0.removeValue(forKey: "repository") }
            edited(2) { $0["createdAt"] = "yesterday" }
        }
        let stub = Stub([try Fixture.answer("candidates-page-3"), details, try Fixture.answer("alerts-none")])
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: scope)

        #expect(updates.count == 11)
        #expect(!updates.contains { [458, 457, 456].contains($0.number) })
        #expect(await adapter.lastDiagnostics()?.skippedPullRequests == 3)
    }

    @Test("errors that come together with data do not fail the refresh")
    func partialErrors() async throws {
        var root = try #require(
            try JSONSerialization.jsonObject(with: Fixture.data("candidates-empty")) as? [String: Any])
        root["errors"] = [["type": "FORBIDDEN", "message": "Resource protected by organization SAML enforcement."]]
        let stub = Stub([.http(body: try JSONSerialization.data(withJSONObject: root))])
        let adapter = makeAdapter(stub)

        #expect(try await adapter.listUpdatePullRequests(in: scope).isEmpty)
        #expect(
            await adapter.lastDiagnostics()?.partialErrors == ["Resource protected by organization SAML enforcement."])
    }

    @Test("a repeated cursor does not loop forever")
    func repeatedCursor() async throws {
        let page = try Fixture.answer("candidates-page-1")
        let stub = Stub([page, page, try Fixture.answer("details"), try Fixture.answer("alerts-none")])

        _ = try await makeAdapter(stub).listUpdatePullRequests(in: scope)

        #expect(stub.requests.count == 4)
        #expect(stub.detailRequests.first?.ids?.count == 5)
    }

    // MARK: Host

    @Test(
        "an invalid host is reported before anything is sent",
        arguments: ["", "https://github.com", "github.com/x", "a b"])
    func invalidHost(_ host: String) async {
        let stub = Stub([])
        let adapter = makeAdapter(stub, host: host)

        #expect(
            await adapterError { try await adapter.checkAuth() }
                == .unexpected("The configured host is not a valid host name."))
        #expect(stub.requests.isEmpty)
    }

    // MARK: Token secrecy

    @Test("no error ever contains the token")
    func tokenStaysOutOfErrors() async throws {
        let answers: [Stub.Answer] = [
            try Fixture.answer("error-bad-credentials", status: 401),
            try Fixture.answer("error-rate-limited"),
            .failure(.notConnectedToInternet),
            .http(status: 500, body: Data(testToken.utf8)),
            .http(body: Data("{\"data\":null,\"errors\":[{\"message\":\"x\"}]}".utf8)),
            .http(body: Data(testToken.utf8)),
        ]
        for answer in answers {
            let adapter = makeAdapter(Stub([answer]))
            do {
                _ = try await adapter.listUpdatePullRequests(in: scope)
                Issue.record("Expected an error")
            } catch {
                #expect(!String(describing: error).contains(testToken))
                #expect(!String(reflecting: error).contains(testToken))
                #expect(!error.localizedDescription.contains(testToken))
            }
        }
    }
}
