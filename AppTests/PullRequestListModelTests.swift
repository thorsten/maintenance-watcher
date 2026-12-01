import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@MainActor
@Suite("Pull request list model")
struct PullRequestListModelTests {
    private let mockList = MockData.pullRequests(now: testNow)

    private func makeModel(
        _ adapter: any PlatformAdapter,
        cache: any ListCaching = NoListCache(),
        links: any LinkOpening = NoLinkOpener()
    ) -> PullRequestListModel {
        PullRequestListModel(adapter: adapter, isMock: true, cache: cache, links: links, now: { testNow })
    }

    private func loadedModel(links: any LinkOpening = NoLinkOpener()) async -> PullRequestListModel {
        let model = makeModel(MockAdapter(now: testNow), links: links)
        await model.refresh()
        return model
    }

    // MARK: Refresh

    @Test("starts empty, without error and without a refresh time")
    func initialState() {
        let model = makeModel(MockAdapter(now: testNow))

        #expect(model.groups.isEmpty)
        #expect(model.counter == 0)
        #expect(model.lastRefresh == nil)
        #expect(model.failures.isEmpty)
        #expect(!model.isRefreshing)
        #expect(model.status == .normal)
    }

    @Test("a refresh shows the mock list, grouped and sorted, with the counter")
    func refreshWithMockData() async {
        let model = await loadedModel()

        #expect(model.counter == MockData.needsReviewCount)
        #expect(model.totalCount == 10)
        #expect(model.groups.map(\.repository.name) == ["storefront", "billing-api", "docs-site", "infra"])
        // F4 within a group: security, then agent-prepared, then CI green, then the oldest.
        #expect(model.groups.first?.pullRequests.map(\.number) == [412, 409, 405, 398])
        #expect(model.lastRefresh == testNow)
        #expect(model.failures.isEmpty)
        #expect(!model.isRefreshing)
    }

    @Test("an empty result is the empty state, not an error")
    func emptyState() async {
        let model = makeModel(MockAdapter.empty)

        await model.refresh()

        #expect(model.groups.isEmpty)
        #expect(model.counter == 0)
        #expect(model.lastRefresh == testNow)
        #expect(model.failures.isEmpty)
        #expect(model.status == .normal)
    }

    @Test("a failed first refresh reports the error")
    func errorState() async {
        let model = makeModel(MockAdapter.failing(.auth))

        await model.refresh()

        #expect(model.failures.map(\.error) == [.auth])
        #expect(model.groups.isEmpty)
        #expect(model.lastRefresh == nil)
        #expect(model.status == .error)
    }

    @Test("a failed refresh keeps the last known list and its time (F11)")
    func failedRefreshKeepsList() async {
        let adapter = ScriptedAdapter(results: [.success(mockList), .failure(.network), .success([])])
        let model = makeModel(adapter)

        await model.refresh()
        await model.refresh()

        #expect(model.failures.map(\.error) == [.network])
        #expect(model.counter == MockData.needsReviewCount)
        #expect(model.groups.count == 4)
        #expect(model.lastRefresh == testNow)

        await model.refresh()

        #expect(model.failures.isEmpty)
        #expect(model.groups.isEmpty)
        #expect(model.counter == 0)
    }

    // MARK: Menu bar status

    @Test("the menu bar status: error before attention before normal")
    func status() async {
        let quiet = mockList.filter { !$0.isSecurity && $0.ci != .failing }
        let adapter = ScriptedAdapter(results: [
            .success(quiet), .success(mockList), .failure(.network), .success(quiet),
        ])
        let model = makeModel(adapter)

        await model.refresh()
        #expect(model.status == .normal)
        await model.refresh()
        #expect(model.status == .attention)
        await model.refresh()
        #expect(model.status == .error)
        await model.refresh()
        #expect(model.status == .normal)
    }

    // MARK: Cache

    @Test("a failed pass still writes the kept lists to the cache")
    func savesToCache() async {
        let cache = MemoryCache()
        let clock = TestClock()
        let model = PullRequestListModel(
            adapter: ScriptedAdapter(results: [.success(mockList), .failure(.network)]), isMock: true, cache: cache,
            now: { [clock] in clock.now })

        await model.refresh()
        #expect(cache.current[.primary]?.pullRequests == mockList)
        #expect(cache.current[.primary]?.fetchedAt == testNow)

        clock.advance(by: 300)
        await model.refresh()
        #expect(cache.saveCount == 2)
        #expect(cache.current[.primary]?.pullRequests == mockList)
        #expect(cache.current[.primary]?.fetchedAt == testNow)
    }

    @Test("after a restart the cached list is shown at once, with its age")
    func restoresFromCache() async {
        let savedAt = testNow.addingTimeInterval(-3600)
        let cached = [AccountID.primary: AccountState(pullRequests: mockList, fetchedAt: savedAt)]
        let model = makeModel(MockAdapter.failing(.network), cache: MemoryCache(cached))

        #expect(model.counter == MockData.needsReviewCount)
        #expect(model.groups.count == 4)
        #expect(model.lastRefresh == savedAt)
        #expect(model.status == .attention)

        // Offline: the list and its age stay, with one error.
        await model.refresh()

        #expect(model.groups.count == 4)
        #expect(model.lastRefresh == savedAt)
        #expect(model.failures.map(\.error) == [.network])
    }

    // MARK: Schedule

    @Test("the next refresh is due after the interval, later while the rate limit is low")
    func schedule() async {
        let low = RateLimitStatus(limit: 5000, remaining: 100, resetAt: testNow.addingTimeInterval(600))
        let model = makeModel(ScriptedAdapter(results: [.success([])], rateLimit: low))
        #expect(model.nextRefreshDelay == 300)
        #expect(!model.isScheduleStretched)

        await model.refresh()

        #expect(model.states[.primary]?.rateLimit == low)
        #expect(model.nextRefreshDelay == 605)
        #expect(model.isScheduleStretched)

        model.refreshInterval = 30
        #expect(model.nextRefreshDelay == 180)
    }

    @Test("after a rate-limit answer the next refresh waits for the reset")
    func scheduleAfterRateLimit() async {
        let reset = testNow.addingTimeInterval(1800)
        let model = makeModel(MockAdapter.failing(.rateLimited(resetAt: reset)))

        await model.refresh()

        #expect(model.nextRefreshDelay == 1805)
        #expect(model.isScheduleStretched)
    }

    // MARK: Keyboard

    @Test("arrow keys move through the rows in list order and stop at the ends")
    func moveSelection() async {
        let model = await loadedModel()
        let rows = model.visibleRows.map(\.number)
        #expect(rows == [412, 409, 405, 398, 83, 85, 88, 27, 31, 150])
        #expect(model.selection == nil)

        model.moveSelection(by: 1)
        #expect(model.selection?.number == 412)
        model.moveSelection(by: 1)
        model.moveSelection(by: 1)
        #expect(model.selection?.number == 405)
        model.moveSelection(by: -1)
        #expect(model.selection?.number == 409)
        for _ in 0..<20 { model.moveSelection(by: 1) }
        #expect(model.selection?.number == 150)
        for _ in 0..<20 { model.moveSelection(by: -1) }
        #expect(model.selection?.number == 412)
    }

    @Test("arrow up without a selection starts at the last row")
    func moveUpFromNothing() async {
        let model = await loadedModel()

        model.moveSelection(by: -1)

        #expect(model.selection?.number == 150)
    }

    @Test("collapsed groups are skipped, and a selection inside one is dropped")
    func collapsedGroups() async {
        let model = await loadedModel()
        let billing = model.groups[1]
        model.select(billing.pullRequests[0])

        model.toggleCollapsed(billing)

        #expect(model.isCollapsed(billing))
        #expect(model.selection == nil)
        #expect(model.visibleRows.map(\.number) == [412, 409, 405, 398, 27, 31, 150])

        model.toggleCollapsed(billing)
        #expect(model.visibleRows.count == 10)
    }

    @Test("moving in an empty list does nothing")
    func moveInEmptyList() {
        let model = makeModel(MockAdapter.empty)

        model.moveSelection(by: 1)

        #expect(model.selection == nil)
        #expect(!model.openSelection())
    }

    @Test("a selection survives a refresh while its pull request is still open")
    func selectionSurvivesRefresh() async {
        let adapter = ScriptedAdapter(results: [
            .success(mockList), .success(mockList), .success(Array(mockList.dropFirst())),
        ])
        let model = makeModel(adapter)
        await model.refresh()
        model.moveSelection(by: 1)
        #expect(model.selection?.number == 412)

        await model.refresh()
        #expect(model.selection?.number == 412)

        await model.refresh()
        #expect(model.selection == nil)
    }

    @Test("only grouped updates expand")
    func expand() async throws {
        let model = await loadedModel()
        let grouped = try #require(model.visibleRows.first { $0.number == 409 })
        let single = try #require(model.visibleRows.first { $0.number == 405 })

        model.toggleExpanded(grouped)
        model.toggleExpanded(single)

        #expect(model.isExpanded(grouped))
        #expect(!model.isExpanded(single))
        model.toggleExpanded(grouped)
        #expect(!model.isExpanded(grouped))
    }

    // MARK: Links

    @Test("Enter opens the selected pull request in the browser")
    func openSelection() async {
        let links = RecordingLinks()
        let model = await loadedModel(links: links)

        #expect(!model.openSelection())
        model.moveSelection(by: 1)
        #expect(model.openSelection())

        #expect(links.opened.map(\.absoluteString) == ["https://github.com/acme/storefront/pull/412"])
    }

    @Test("the secondary action copies the link")
    func copyLink() async throws {
        let links = RecordingLinks()
        let model = await loadedModel(links: links)
        let pullRequest = try #require(model.visibleRows.last)

        #expect(model.copyLink(of: pullRequest))

        #expect(links.copied.map(\.absoluteString) == ["https://github.com/acme/infra/pull/150"])
        #expect(links.opened.isEmpty)
    }

    @Test(
        "a link that is not https on the configured host is neither opened nor copied",
        arguments: [
            "http://github.com/acme/storefront/pull/412",
            "https://evil.example.com/acme/storefront/pull/412",
            "file:///Applications/Calculator.app",
            "javascript:alert(1)",
        ]
    )
    func refusesForeignLinks(_ address: String) async throws {
        let links = RecordingLinks()
        let model = await loadedModel(links: links)
        let url = try #require(URL(string: address))
        let hostile = try #require(model.visibleRows.first).with(webURL: url)

        #expect(!model.open(hostile))
        #expect(!model.copyLink(of: hostile))

        #expect(links.opened.isEmpty)
        #expect(links.copied.isEmpty)
    }
}
