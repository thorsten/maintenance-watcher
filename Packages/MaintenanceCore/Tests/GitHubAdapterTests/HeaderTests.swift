import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

/// What an answer's headers and status must never do to the app: lead it elsewhere, set a cookie, or block an
/// account for good.
@Suite("GitHub adapter: redirects, cookies and rate limit headers")
struct HeaderTests {
    private let scope = Scope(owners: ["octocat"])

    private func refreshError(_ stub: Stub, clock: TestClock = TestClock(recordingTime)) async -> AdapterError? {
        let adapter = makeAdapter(stub, clock: clock)
        return await adapterError { try await adapter.listUpdatePullRequests(in: scope) }
    }

    @Test(
        "a redirect is not followed: no second request leaves, and the 302 is the result",
        arguments: ["https://evil.example.org/graphql", "https://api.github.com/other"]
    )
    func redirectNotFollowed(_ location: String) async throws {
        let stub = Stub([.redirect(location: location), try Fixture.answer("candidates-empty")])

        #expect(await refreshError(stub) == .unexpected("GitHub answered with HTTP status 302."))
        #expect(stub.requests.count == 1)
    }

    @Test("a request handles no cookies: accounts on one host share no session state")
    func noCookies() async throws {
        let client = GraphQLClient(
            host: "github.com", tokenProvider: { testToken }, session: .shared, now: { recordingTime })

        let request = try await client.makeRequest(query: Queries.viewer, variables: [:])

        #expect(request.httpShouldHandleCookies == false)
    }

    @Test(
        "a wait GitHub asks for is capped at an hour, and one that is not finite or negative is a minute",
        arguments: [("1e30", 3600.0), ("7200", 3600.0), ("inf", 60.0), ("nan", 60.0), ("-5", 60.0)])
    func implausibleRetryAfter(_ header: String, _ expected: TimeInterval) async throws {
        let stub = Stub([.http(status: 429, headers: ["Retry-After": header], body: Data())])

        #expect(await refreshError(stub) == .rateLimited(resetAt: recordingTime.addingTimeInterval(expected)))
    }

    @Test("a reset header far in the future is capped at an hour", arguments: ["1e30", "inf", "99999999999"])
    func implausibleResetHeader(_ header: String) async throws {
        let headers = ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": header]
        let stub = Stub([.http(status: 403, headers: headers, body: Data())])

        let error = await refreshError(stub)
        guard case .rateLimited(let resetAt?) = error else {
            Issue.record("Expected a rate limit with a reset time, got \(String(describing: error))")
            return
        }
        #expect(resetAt.timeIntervalSince(recordingTime) <= 3600)
        #expect(resetAt > recordingTime)
    }
}
