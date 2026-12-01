import Foundation
import MaintenanceCore
import Testing

private actor CallCounter {
    private(set) var count = 0
    func increment() { count += 1 }
}

private struct CountingAdapter: PlatformAdapter {
    let platform: Platform = .gitHub
    let counter: CallCounter
    let pullRequests: [UpdatePullRequest]

    func checkAuth() async throws -> AccountInfo { AccountInfo(login: "octocat") }
    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        await counter.increment()
        return pullRequests
    }
}

private struct LimitedAdapter: PlatformAdapter, RateLimitReporting {
    let platform: Platform = .gitHub
    let error: AdapterError
    let status: RateLimitStatus

    func checkAuth() async throws -> AccountInfo { AccountInfo(login: "octocat") }
    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] { throw error }
    func rateLimitStatus() async -> RateLimitStatus? { status }
}

private struct ThrowingAdapter: PlatformAdapter {
    let platform: Platform = .gitHub
    func checkAuth() async throws -> AccountInfo { throw CancellationError() }
    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] { throw CancellationError() }
}

@Suite("Refresh over several accounts")
struct AccountRefreshTests {
    private let a = AccountID("a")
    private let b = AccountID("b")
    private let now = Fixtures.now
    private var old: Date { now.addingTimeInterval(-3600) }

    private func source(_ id: AccountID, _ adapter: any PlatformAdapter) -> AccountSource {
        AccountSource(id: id, adapter: adapter, scope: .default)
    }

    private func run(
        _ sources: [AccountSource], previous: [AccountID: AccountState] = [:]
    ) async -> [AccountID: AccountState] {
        let now = now
        return await AccountRefresh.run(sources, previous: previous, now: { now })
    }

    private func numbers(_ state: AccountState?) -> [Int]? { state?.pullRequests.map(\.number) }

    @Test("success replaces the list and the time and clears the error")
    func success() async {
        let previous = AccountState(
            pullRequests: [Fixtures.pullRequest(number: 1)], fetchedAt: old, error: .network)
        let adapter = MockAdapter(pullRequests: [Fixtures.pullRequest(number: 2), Fixtures.pullRequest(number: 3)])
        let result = await run([source(a, adapter)], previous: [a: previous])
        #expect(numbers(result[a]) == [2, 3])
        #expect(result[a]?.fetchedAt == now)
        #expect(result[a]?.error == nil)
    }

    @Test("a failed account keeps its list and its time")
    func failureKeeps() async {
        let previous = AccountState(pullRequests: [Fixtures.pullRequest(number: 1)], fetchedAt: old)
        let result = await run([source(a, MockAdapter.failing(.auth))], previous: [a: previous])
        #expect(numbers(result[a]) == [1])
        #expect(result[a]?.fetchedAt == old)
        #expect(result[a]?.error == .auth)
    }

    @Test("one account's failure changes nothing about another's result")
    func isolation() async {
        let previous = AccountState(pullRequests: [Fixtures.pullRequest(number: 1)], fetchedAt: old)
        let result = await run(
            [
                source(a, MockAdapter.failing(.network)),
                source(b, MockAdapter(pullRequests: [Fixtures.pullRequest(number: 7)])),
            ],
            previous: [a: previous])
        #expect(numbers(result[a]) == [1])
        #expect(result[a]?.fetchedAt == old)
        #expect(result[a]?.error == .network)
        #expect(numbers(result[b]) == [7])
        #expect(result[b]?.fetchedAt == now)
        #expect(result[b]?.error == nil)
    }

    @Test("an error of another kind is never passed on")
    func otherError() async {
        let result = await run([source(a, ThrowingAdapter())])
        #expect(result[a]?.error == .unexpected("Unexpected error."))
    }

    @Test("a rate-limited account is not asked before its reset")
    func rateLimitedWaits() async {
        let counter = CallCounter()
        let previous = AccountState(
            pullRequests: [Fixtures.pullRequest(number: 1)], fetchedAt: old,
            error: .rateLimited(resetAt: now.addingTimeInterval(60)))
        let adapter = CountingAdapter(counter: counter, pullRequests: [Fixtures.pullRequest(number: 2)])
        let result = await run([source(a, adapter)], previous: [a: previous])
        #expect(await counter.count == 0)
        #expect(result[a] == previous)
    }

    @Test("a rate-limited account is asked again after its reset")
    func rateLimitedAfterReset() async {
        let counter = CallCounter()
        let previous = AccountState(
            pullRequests: [Fixtures.pullRequest(number: 1)], fetchedAt: old,
            error: .rateLimited(resetAt: now.addingTimeInterval(-1)))
        let adapter = CountingAdapter(counter: counter, pullRequests: [Fixtures.pullRequest(number: 2)])
        let result = await run([source(a, adapter)], previous: [a: previous])
        #expect(await counter.count == 1)
        #expect(numbers(result[a]) == [2])
        #expect(result[a]?.error == nil)
    }

    @Test("a rate limit without a reset time is asked again")
    func rateLimitedWithoutReset() async {
        let counter = CallCounter()
        let previous = AccountState(fetchedAt: old, error: .rateLimited(resetAt: nil))
        let adapter = CountingAdapter(counter: counter, pullRequests: [])
        _ = await run([source(a, adapter)], previous: [a: previous])
        #expect(await counter.count == 1)
    }

    @Test("an account that is gone is not in the result")
    func goneAccount() async {
        let previous = [a: AccountState(fetchedAt: old), b: AccountState(fetchedAt: old)]
        let result = await run([source(b, MockAdapter(pullRequests: []))], previous: previous)
        #expect(Set(result.keys) == [b])
    }

    @Test("an account that never succeeded and fails contributes nothing")
    func neverSucceeded() async {
        let result = await run([source(a, MockAdapter.failing(.network))])
        #expect(result[a]?.pullRequests.isEmpty == true)
        #expect(result[a]?.fetchedAt == nil)
        #expect(result[a]?.error != nil)
    }

    @Test("the rate limit is read after the attempt, failed or not")
    func rateLimitRead() async {
        let status = RateLimitStatus(limit: 5000, remaining: 12, resetAt: now.addingTimeInterval(600))
        let result = await run([source(a, LimitedAdapter(error: .network, status: status))])
        #expect(result[a]?.rateLimit == status)
        #expect(result[a]?.error == .network)
    }

    @Test("no sources give no states")
    func noSources() async {
        #expect(await run([]).isEmpty)
    }

    @Test("the state survives a JSON round trip without its error and rate limit")
    func roundTrip() throws {
        let state = AccountState(
            pullRequests: [Fixtures.pullRequest(number: 4)], fetchedAt: now, error: .network,
            rateLimit: RateLimitStatus(limit: 5000, remaining: 1, resetAt: now))
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(AccountState.self, from: data)
        #expect(decoded.pullRequests == state.pullRequests)
        #expect(decoded.fetchedAt == state.fetchedAt)
        #expect(decoded.error == nil)
        #expect(decoded.rateLimit == nil)
    }
}
