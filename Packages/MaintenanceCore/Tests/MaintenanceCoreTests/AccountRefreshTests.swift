import Foundation
import MaintenanceCore
import Testing

private actor CallCounter {
    private(set) var calls = 0
    func increment() { calls += 1 }
}

private struct CountingAdapter: PlatformAdapter {
    let platform: Platform = .gitHub
    let counter: CallCounter
    let pullRequests: [UpdatePullRequest]

    func checkAuth() async throws -> AccountInfo { AccountInfo(login: "octocat") }
    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope))
    }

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
    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope))
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] { throw error }
    func rateLimitStatus() async -> RateLimitStatus? { status }
}

private struct ExplainingAdapter: PlatformAdapter {
    let platform: Platform = .gitHub
    let diagnostics: RefreshDiagnostics

    func checkAuth() async throws -> AccountInfo { AccountInfo(login: "octocat") }
    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: [], diagnostics: diagnostics)
    }
}

private struct ThrowingAdapter: PlatformAdapter {
    let platform: Platform = .gitHub
    func checkAuth() async throws -> AccountInfo { throw CancellationError() }
    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope))
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] { throw CancellationError() }
}

/// Lets a test wait until adapters are suspended and release them again, without any sleeping.
private actor Gate {
    private var entered = 0
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var watchers: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func pass() async {
        entered += 1
        let ready = watchers.filter { $0.count <= entered }
        watchers.removeAll { $0.count <= entered }
        for watcher in ready { watcher.continuation.resume() }
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }

    func waitUntilEntered(_ count: Int) async {
        if entered >= count { return }
        await withCheckedContinuation { watchers.append((count, $0)) }
    }
}

/// Suspends in `listUpdatePullRequests` until its task is cancelled, then answers with a list as if it had
/// finished: a cancelled attempt that is not told apart from a good one by the adapter.
private struct SuspendingAdapter: PlatformAdapter {
    let platform: Platform = .gitHub
    let gate: Gate
    let pullRequests: [UpdatePullRequest]

    func checkAuth() async throws -> AccountInfo { AccountInfo(login: "octocat") }
    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope))
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        await withTaskCancellationHandler {
            await gate.pass()
        } onCancel: {
            Task { await gate.open() }
        }
        return pullRequests
    }
}

@Suite("Refresh over several accounts")
struct AccountRefreshTests {
    private let first = AccountID("a")
    private let second = AccountID("b")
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
        let result = await run([source(first, adapter)], previous: [first: previous])
        #expect(numbers(result[first]) == [2, 3])
        #expect(result[first]?.fetchedAt == now)
        #expect(result[first]?.error == nil)
    }

    @Test("what a refresh found out is kept with its list, and a failed refresh keeps the last findings")
    func keepsDiagnostics() async {
        var found = RefreshDiagnostics()
        found.requestCount = 4
        let explained = await run([source(first, ExplainingAdapter(diagnostics: found))])
        #expect(explained[first]?.diagnostics == found)

        let failed = await run([source(first, MockAdapter.failing(.network))], previous: explained)
        #expect(failed[first]?.diagnostics == found)
        #expect(failed[first]?.error == .network)
    }

    @Test("a failed account keeps its list and its time")
    func failureKeeps() async {
        let previous = AccountState(pullRequests: [Fixtures.pullRequest(number: 1)], fetchedAt: old)
        let result = await run([source(first, MockAdapter.failing(.auth))], previous: [first: previous])
        #expect(numbers(result[first]) == [1])
        #expect(result[first]?.fetchedAt == old)
        #expect(result[first]?.error == .auth)
    }

    @Test("one account's failure changes nothing about another's result")
    func isolation() async {
        let previous = AccountState(pullRequests: [Fixtures.pullRequest(number: 1)], fetchedAt: old)
        let result = await run(
            [
                source(first, MockAdapter.failing(.network)),
                source(second, MockAdapter(pullRequests: [Fixtures.pullRequest(number: 7)])),
            ],
            previous: [first: previous])
        #expect(numbers(result[first]) == [1])
        #expect(result[first]?.fetchedAt == old)
        #expect(result[first]?.error == .network)
        #expect(numbers(result[second]) == [7])
        #expect(result[second]?.fetchedAt == now)
        #expect(result[second]?.error == nil)
    }

    @Test("an error of another kind is never passed on")
    func otherError() async {
        let result = await run([source(first, ThrowingAdapter())])
        #expect(result[first]?.error == .unexpected("Unexpected error."))
    }

    @Test("a rate-limited account is not asked before its reset")
    func rateLimitedWaits() async {
        let counter = CallCounter()
        let previous = AccountState(
            pullRequests: [Fixtures.pullRequest(number: 1)], fetchedAt: old,
            error: .rateLimited(resetAt: now.addingTimeInterval(60)))
        let adapter = CountingAdapter(counter: counter, pullRequests: [Fixtures.pullRequest(number: 2)])
        let result = await run([source(first, adapter)], previous: [first: previous])
        #expect(await counter.calls == 0)
        #expect(result[first] == previous)
    }

    @Test("a rate-limited account is asked again after its reset")
    func rateLimitedAfterReset() async {
        let counter = CallCounter()
        let previous = AccountState(
            pullRequests: [Fixtures.pullRequest(number: 1)], fetchedAt: old,
            error: .rateLimited(resetAt: now.addingTimeInterval(-1)))
        let adapter = CountingAdapter(counter: counter, pullRequests: [Fixtures.pullRequest(number: 2)])
        let result = await run([source(first, adapter)], previous: [first: previous])
        #expect(await counter.calls == 1)
        #expect(numbers(result[first]) == [2])
        #expect(result[first]?.error == nil)
    }

    @Test("a rate limit without a reset time is asked again")
    func rateLimitedWithoutReset() async {
        let counter = CallCounter()
        let previous = AccountState(fetchedAt: old, error: .rateLimited(resetAt: nil))
        let adapter = CountingAdapter(counter: counter, pullRequests: [])
        _ = await run([source(first, adapter)], previous: [first: previous])
        #expect(await counter.calls == 1)
    }

    @Test("an account that is gone is not in the result")
    func goneAccount() async {
        let previous = [first: AccountState(fetchedAt: old), second: AccountState(fetchedAt: old)]
        let result = await run([source(second, MockAdapter(pullRequests: []))], previous: previous)
        #expect(Set(result.keys) == [second])
    }

    @Test("an account that never succeeded and fails contributes nothing")
    func neverSucceeded() async {
        let result = await run([source(first, MockAdapter.failing(.network))])
        #expect(result[first]?.pullRequests.isEmpty == true)
        #expect(result[first]?.fetchedAt == nil)
        #expect(result[first]?.error != nil)
    }

    @Test("the rate limit is read after the attempt, failed or not")
    func rateLimitRead() async {
        let status = RateLimitStatus(limit: 5000, remaining: 12, resetAt: now.addingTimeInterval(600))
        let result = await run([source(first, LimitedAdapter(error: .network, status: status))])
        #expect(result[first]?.rateLimit == status)
        #expect(result[first]?.error == .network)
    }

    @Test("a cancelled pass leaves every account as it was")
    func cancelledPassKeepsEveryState() async {
        let gate = Gate()
        let fresh = [Fixtures.pullRequest(number: 9)]
        let previous = [
            first: AccountState(pullRequests: [Fixtures.pullRequest(number: 1)], fetchedAt: old),
            second: AccountState(fetchedAt: old, error: .rateLimited(resetAt: nil)),
        ]
        let sources = [
            source(first, SuspendingAdapter(gate: gate, pullRequests: fresh)),
            source(second, SuspendingAdapter(gate: gate, pullRequests: fresh)),
        ]
        let now = now
        let task = Task { await AccountRefresh.run(sources, previous: previous, now: { now }) }
        await gate.waitUntilEntered(2)
        task.cancel()
        let result = await task.value
        #expect(result == previous)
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
