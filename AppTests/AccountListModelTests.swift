import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

/// A clock the test moves on by hand.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = testNow

    var now: Date { lock.withLock { current } }

    func advance(by seconds: TimeInterval) {
        lock.withLock { current = current.addingTimeInterval(seconds) }
    }
}

@MainActor
@Suite("Pull request list model: several accounts")
struct AccountListModelTests {
    let mockList = MockData.pullRequests(now: testNow)
    let clock = TestClock()
    let second = AccountID("b")

    /// Two pull requests that count, on the enterprise host.
    var enterprise: [UpdatePullRequest] {
        mockList.filter { [412, 405].contains($0.number) }.map { $0.moved(to: "ghe.example.com") }
    }

    func makeModel(
        _ accounts: [ConfiguredAccount],
        cache: any ListCaching = NoListCache(),
        links: any LinkOpening = NoLinkOpener(),
        ledger: MemoryLedgerStore = MemoryLedgerStore(),
        notifier: RecordingNotifier = RecordingNotifier()
    ) -> PullRequestListModel {
        PullRequestListModel(
            accounts: accounts, isMock: true, cache: cache, links: links, ledgerStore: ledger, notifier: notifier,
            now: { [clock] in clock.now }
        )
    }

    func rows(on host: String, of model: PullRequestListModel) -> [UpdatePullRequest] {
        model.visibleRows.filter { $0.repository.host == host }
    }

    @Test("the lists of all accounts make one list and one counter")
    func merged() async {
        let model = makeModel([
            account("a", adapter: MockAdapter(now: testNow)),
            account("b", host: "ghe.example.com", adapter: MockAdapter(pullRequests: enterprise)),
        ])

        await model.refresh()

        #expect(model.totalCount == mockList.count + 2)
        #expect(model.counter == MockData.needsReviewCount + 2)
        #expect(model.failures.isEmpty)
    }

    @Test("a failed account keeps its list and is named")
    func failedAccountKeepsList() async {
        let switchable = SwitchableAdapter(enterprise)
        let model = makeModel([
            account("a", adapter: MockAdapter(now: testNow)),
            account("b", host: "ghe.example.com", adapter: switchable),
        ])
        await model.refresh()
        let firstPass = clock.now

        clock.advance(by: 300)
        await switchable.fail(with: .network)
        await model.refresh()

        #expect(rows(on: "ghe.example.com", of: model).count == 2)
        #expect(model.failures.map(\.account) == [second])
        #expect(model.status == .error)
        #expect(model.failures.first?.listFrom == firstPass)
        #expect(model.displayName(of: second) == "ghe.example.com")
    }

    @Test("the other account is fresh while one fails")
    func otherAccountFresh() async {
        let first = SwitchableAdapter(mockList)
        let switchable = SwitchableAdapter(enterprise)
        let model = makeModel([
            account("a", adapter: first),
            account("b", host: "ghe.example.com", adapter: switchable),
        ])
        await model.refresh()

        await first.set(Array(mockList.dropFirst()))
        await switchable.fail(with: .network)
        await model.refresh()

        #expect(model.totalCount == mockList.count - 1 + 2)
        #expect(!model.visibleRows.contains { $0.id == mockList[0].id })
    }

    @Test("a failed account does not notify again when it comes back")
    func noRepeatAfterFailure() async {
        let notifier = RecordingNotifier()
        let switchable = SwitchableAdapter(enterprise)
        let model = makeModel(
            [
                account("a", adapter: MockAdapter(now: testNow)),
                account("b", host: "ghe.example.com", adapter: switchable),
            ], notifier: notifier)

        await model.refresh()
        let afterFirstPass = notifier.posted.count
        await switchable.fail(with: .network)
        await model.refresh()
        await switchable.set(enterprise)
        await model.refresh()

        #expect(notifier.posted.count == afterFirstPass)
        #expect(model.failures.isEmpty)
    }

    @Test("the first list of an added account does not notify")
    func addedAccountIsQuiet() async throws {
        let notifier = RecordingNotifier()
        let first = account("a", adapter: MockAdapter(now: testNow))
        let model = makeModel([first], notifier: notifier)
        await model.refresh()
        #expect(notifier.posted.isEmpty)

        let security = try #require(enterprise.first { $0.isSecurity })
        let switchable = SwitchableAdapter([security])
        model.reconfigure(accounts: [first, account("b", host: "ghe.example.com", adapter: switchable)])
        await model.refresh()
        #expect(notifier.posted.isEmpty)

        let newer = try #require(MockData.agentStates(now: testNow).first { $0.isSecurity })
            .moved(to: "ghe.example.com")
        await switchable.set([security, newer])
        await model.refresh()

        #expect(notifier.posted.map(\.url) == [newer.webURL])
    }

    @Test("a removed account's list is gone at once")
    func removedAccount() async {
        let first = account("a", adapter: MockAdapter(now: testNow))
        let model = makeModel([
            first, account("b", host: "ghe.example.com", adapter: MockAdapter(pullRequests: enterprise)),
        ])
        await model.refresh()

        model.reconfigure(accounts: [first])

        #expect(rows(on: "ghe.example.com", of: model).isEmpty)
        #expect(model.states[second] == nil)
        #expect(model.totalCount == mockList.count)
    }

    @Test("an account removed during a refresh does not come back")
    func removedInFlight() async {
        let first = account("a", adapter: MockAdapter(now: testNow))
        let switchable = SwitchableAdapter(enterprise)
        let model = makeModel([first, account("b", host: "ghe.example.com", adapter: switchable)])
        await switchable.hold()

        let pass = Task { await model.refresh() }
        await switchable.waitUntilHeld()
        model.reconfigure(accounts: [first])
        await switchable.release()
        await pass.value

        #expect(rows(on: "ghe.example.com", of: model).isEmpty)
        #expect(model.states[second] == nil)
        #expect(model.totalCount == mockList.count)
    }

    @Test("a list fetched for the old host is not kept after the host changed")
    func hostChangedInFlight() async {
        let first = account("a", adapter: MockAdapter(now: testNow))
        let switchable = SwitchableAdapter(enterprise)
        let model = makeModel([first, account("b", host: "ghe.example.com", adapter: switchable)])
        await switchable.hold()

        let pass = Task { await model.refresh() }
        await switchable.waitUntilHeld()
        model.reconfigure(accounts: [first, account("b", host: "ghe2.example.com", adapter: switchable)])
        await switchable.release()
        await pass.value

        #expect(rows(on: "ghe.example.com", of: model).isEmpty)
        #expect(model.states[second] == nil)
    }

    @Test("a link is opened only on the host of a configured account")
    func linksPerHost() async throws {
        let links = RecordingLinks()
        let model = makeModel(
            [
                account("a", adapter: MockAdapter(now: testNow)),
                account("b", host: "GHE.example.com", adapter: MockAdapter(pullRequests: enterprise)),
            ], links: links)
        await model.refresh()
        let onEnterprise = try #require(rows(on: "ghe.example.com", of: model).first)
        let foreign = mockList[0].moved(to: "evil.example.com")

        #expect(model.open(onEnterprise))
        #expect(!model.open(foreign))
        #expect(!model.copyLink(of: foreign))
        model.open(foreign.webURL)
        model.open(onEnterprise.webURL)

        #expect(links.opened == [onEnterprise.webURL, onEnterprise.webURL])
        #expect(links.copied.isEmpty)
    }

    @Test("a link to another configured host than the pull request's own is not opened")
    func linkOnOtherConfiguredHost() async throws {
        let links = RecordingLinks()
        let model = makeModel(
            [
                account("a", adapter: MockAdapter(now: testNow)),
                account("b", host: "ghe.example.com", adapter: MockAdapter(pullRequests: enterprise)),
            ], links: links)
        await model.refresh()
        let onEnterprise = try #require(rows(on: "ghe.example.com", of: model).first)
        let elsewhere = try #require(URL(string: "https://github.com/acme/storefront/pull/1"))
        let crossed = onEnterprise.with(webURL: elsewhere)

        #expect(!model.open(crossed))
        #expect(!model.copyLink(of: crossed))
        #expect(links.opened.isEmpty)
        #expect(links.copied.isEmpty)
    }

    @Test("the cache holds every account and is read back per account")
    func cachePerAccount() async {
        let cache = MemoryCache()
        let accounts = [
            account("a", adapter: MockAdapter(now: testNow)),
            account("b", host: "ghe.example.com", adapter: MockAdapter(pullRequests: enterprise)),
        ]
        await makeModel(accounts, cache: cache).refresh()

        #expect(Set(cache.current.keys) == [AccountID("a"), second])

        let restarted = makeModel(accounts, cache: cache)
        #expect(restarted.totalCount == mockList.count + 2)
        #expect(restarted.lastRefresh == testNow)
    }

    @Test("the schedule is stretched only when every account is low")
    func stretchedOnlyWhenAllLow() async {
        let low = RateLimitStatus(limit: 5000, remaining: 100, resetAt: testNow.addingTimeInterval(600))
        let mixed = makeModel([
            account("a", adapter: ScriptedAdapter(results: [.success([])], rateLimit: low)),
            account("b", adapter: ScriptedAdapter(results: [.success([])])),
        ])
        let allLow = makeModel([
            account("a", adapter: ScriptedAdapter(results: [.success([])], rateLimit: low)),
            account("b", adapter: ScriptedAdapter(results: [.success([])], rateLimit: low)),
        ])

        await mixed.refresh()
        await allLow.refresh()

        #expect(!mixed.isScheduleStretched)
        #expect(mixed.nextRefreshDelay == 300)
        #expect(allLow.isScheduleStretched)
        #expect(allLow.nextRefreshDelay == 605)
    }

    @Test("the oldest list sets the age in the header")
    func oldestListSetsAge() async {
        let switchable = SwitchableAdapter(enterprise)
        let model = makeModel([
            account("a", adapter: MockAdapter(now: testNow)),
            account("b", host: "ghe.example.com", adapter: switchable),
        ])
        await model.refresh()
        let kept = clock.now

        clock.advance(by: 600)
        await switchable.fail(with: .network)
        await model.refresh()

        #expect(model.states[AccountID("a")]?.fetchedAt == clock.now)
        #expect(model.lastRefresh == kept)
    }
}
