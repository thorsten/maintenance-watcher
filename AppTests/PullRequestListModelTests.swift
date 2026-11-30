import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@MainActor
@Suite("Pull request list model")
struct PullRequestListModelTests {
    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    private func makeModel(_ adapter: any PlatformAdapter) -> PullRequestListModel {
        PullRequestListModel(adapter: adapter, isMock: true, now: { [now] in now })
    }

    @Test("starts empty, without error and without a refresh time")
    func initialState() {
        let model = makeModel(MockAdapter(now: now))

        #expect(model.groups.isEmpty)
        #expect(model.counter == 0)
        #expect(model.lastRefresh == nil)
        #expect(model.error == nil)
        #expect(!model.isRefreshing)
    }

    @Test("a refresh shows the mock list, grouped, with the counter")
    func refreshWithMockData() async {
        let model = makeModel(MockAdapter(now: now))

        await model.refresh()

        #expect(model.counter == MockData.needsReviewCount)
        #expect(model.totalCount == 10)
        #expect(model.groups.map(\.repository.name) == ["storefront", "billing-api", "docs-site", "infra"])
        #expect(model.lastRefresh == now)
        #expect(model.error == nil)
        #expect(!model.isRefreshing)
    }

    @Test("an empty result is the empty state, not an error")
    func emptyState() async {
        let model = makeModel(MockAdapter.empty)

        await model.refresh()

        #expect(model.groups.isEmpty)
        #expect(model.counter == 0)
        #expect(model.lastRefresh == now)
        #expect(model.error == nil)
    }

    @Test("a failed first refresh reports the error")
    func errorState() async {
        let model = makeModel(MockAdapter.failing(.auth))

        await model.refresh()

        #expect(model.error == .auth)
        #expect(model.groups.isEmpty)
        #expect(model.lastRefresh == nil)
    }

    @Test("a failed refresh keeps the last known list and its time (F11)")
    func failedRefreshKeepsList() async {
        let adapter = ScriptedAdapter(results: [
            .success(MockData.pullRequests(now: now)),
            .failure(.network),
            .success([]),
        ])
        let model = makeModel(adapter)

        await model.refresh()
        await model.refresh()

        #expect(model.error == .network)
        #expect(model.counter == MockData.needsReviewCount)
        #expect(model.groups.count == 4)
        #expect(model.lastRefresh == now)

        await model.refresh()

        #expect(model.error == nil)
        #expect(model.groups.isEmpty)
        #expect(model.counter == 0)
    }
}

/// Returns one scripted result per call, in order.
private actor ScriptedAdapter: PlatformAdapter {
    nonisolated let platform: Platform = .gitHub
    private var results: [Result<[UpdatePullRequest], AdapterError>]

    init(results: [Result<[UpdatePullRequest], AdapterError>]) {
        self.results = results
    }

    func checkAuth() async throws -> AccountInfo {
        AccountInfo(login: "octocat")
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        guard !results.isEmpty else { throw AdapterError.unexpected("No scripted result left.") }
        return try results.removeFirst().get()
    }
}
