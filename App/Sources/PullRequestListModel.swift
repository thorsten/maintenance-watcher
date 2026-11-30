import Foundation
import MaintenanceCore
import Observation

/// The state behind the menu bar counter and the popover.
///
/// It depends only on the adapter protocol and takes every decision from the core.
@MainActor
@Observable
final class PullRequestListModel {
    private(set) var groups: [RepositoryGroup] = []
    /// The menu bar counter (F5).
    private(set) var counter = 0
    /// All open update pull requests, including drafts and approved ones.
    private(set) var totalCount = 0
    private(set) var lastRefresh: Date?
    private(set) var error: AdapterError?
    private(set) var isRefreshing = false
    let isMock: Bool

    private let adapter: any PlatformAdapter
    private let scope: Scope
    private let now: () -> Date

    init(
        adapter: any PlatformAdapter,
        isMock: Bool = false,
        scope: Scope = .default,
        now: @escaping () -> Date = Date.init
    ) {
        self.adapter = adapter
        self.isMock = isMock
        self.scope = scope
        self.now = now
    }

    /// Fetches the list. A failed refresh keeps the last known list and only sets `error` (F11).
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let pullRequests = try await adapter.listUpdatePullRequests(in: scope)
            let overview = PullRequestOverview(pullRequests: pullRequests)
            groups = overview.groups
            counter = overview.counter
            totalCount = overview.totalCount
            lastRefresh = now()
            error = nil
        } catch let adapterError as AdapterError {
            error = adapterError
        } catch {
            // Never pass an unknown error's text on: it could carry request details.
            self.error = .unexpected("Unexpected error.")
        }
    }
}
