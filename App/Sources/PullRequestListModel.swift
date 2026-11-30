import Foundation
import MaintenanceCore
import Observation

/// What the menu bar item shows besides the counter.
enum MenuBarStatus: Equatable {
    case normal
    /// A security update or a pull request with failed CI is in the list.
    case attention
    /// The last refresh failed.
    case error
    case refreshing
}

/// The state behind the menu bar item and the popover.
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
    private(set) var needsAttention = false
    /// When the list on screen was fetched. After a restart this is the age of the cached list.
    private(set) var lastRefresh: Date?
    private(set) var error: AdapterError?
    private(set) var isRefreshing = false
    private(set) var rateLimit: RateLimitStatus?

    /// Repository groups the owner has collapsed.
    private(set) var collapsed: Set<RepositoryRef> = []
    /// Grouped updates whose packages are shown.
    private(set) var expanded: Set<PullRequestID> = []
    /// The row the keyboard is on.
    private(set) var selection: PullRequestID?

    let isMock: Bool
    let host: String
    var refreshInterval = RefreshPolicy.defaultInterval

    private let adapter: any PlatformAdapter
    private let scope: Scope
    private let cache: any ListCaching
    private let links: any LinkOpening
    private let now: () -> Date

    init(
        adapter: any PlatformAdapter,
        isMock: Bool = false,
        host: String = "github.com",
        scope: Scope = .default,
        cache: any ListCaching = NoListCache(),
        links: any LinkOpening = NoLinkOpener(),
        now: @escaping () -> Date = Date.init
    ) {
        self.adapter = adapter
        self.isMock = isMock
        self.host = host
        self.scope = scope
        self.cache = cache
        self.links = links
        self.now = now
        if let cached = cache.load() {
            show(cached.pullRequests)
            lastRefresh = cached.savedAt
        }
    }

    var status: MenuBarStatus {
        if isRefreshing { return .refreshing }
        if error != nil { return .error }
        return needsAttention ? .attention : .normal
    }

    /// Fetches the list. A failed refresh keeps the last known list and only sets `error` (F11).
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let pullRequests = try await adapter.listUpdatePullRequests(in: scope)
            show(pullRequests)
            lastRefresh = now()
            error = nil
            cache.save(pullRequests, at: now())
        } catch let adapterError as AdapterError {
            error = adapterError
        } catch {
            // Never pass an unknown error's text on: it could carry request details.
            self.error = .unexpected("Unexpected error.")
        }
        if let reporting = adapter as? any RateLimitReporting {
            rateLimit = await reporting.rateLimitStatus()
        }
    }

    private func show(_ pullRequests: [UpdatePullRequest]) {
        let overview = PullRequestOverview(pullRequests: pullRequests)
        groups = overview.groups
        counter = overview.counter
        totalCount = overview.totalCount
        needsAttention = overview.needsAttention
        let present = Set(overview.pullRequests.map(\.id))
        expanded.formIntersection(present)
        if let selection, !present.contains(selection) {
            self.selection = nil
        }
    }

    // MARK: Schedule

    /// Seconds until the next scheduled refresh (F8), stretched while the rate limit is low.
    var nextRefreshDelay: TimeInterval {
        RefreshPolicy.delay(interval: refreshInterval, rateLimit: rateLimit, lastError: error, now: now())
    }

    var isScheduleStretched: Bool {
        RefreshPolicy.isStretched(interval: refreshInterval, rateLimit: rateLimit, lastError: error, now: now())
    }

    // MARK: List state

    func isCollapsed(_ group: RepositoryGroup) -> Bool {
        collapsed.contains(group.repository)
    }

    func toggleCollapsed(_ group: RepositoryGroup) {
        collapsed.formSymmetricDifference([group.repository])
        if let selection, !visibleRows.contains(where: { $0.id == selection }) {
            self.selection = nil
        }
    }

    func isExpanded(_ pullRequest: UpdatePullRequest) -> Bool {
        expanded.contains(pullRequest.id)
    }

    func toggleExpanded(_ pullRequest: UpdatePullRequest) {
        guard pullRequest.updates.count > 1 else { return }
        expanded.formSymmetricDifference([pullRequest.id])
    }

    /// The rows the keyboard can reach: every pull request of a group that is not collapsed, in list order.
    var visibleRows: [UpdatePullRequest] {
        groups.filter { !collapsed.contains($0.repository) }.flatMap(\.pullRequests)
    }

    func select(_ pullRequest: UpdatePullRequest?) {
        selection = pullRequest?.id
    }

    /// Moves the selection down (`1`) or up (`-1`). Without a selection it starts at the first or last row.
    func moveSelection(by offset: Int) {
        let rows = visibleRows
        guard !rows.isEmpty else {
            selection = nil
            return
        }
        guard let current = rows.firstIndex(where: { $0.id == selection }) else {
            selection = (offset >= 0 ? rows.first : rows.last)?.id
            return
        }
        selection = rows[min(max(current + offset, 0), rows.count - 1)].id
    }

    // MARK: Links

    /// Opens the pull request in the default browser. Returns false when its link is not an `https`
    /// address on the configured host; such a link is never opened.
    @discardableResult
    func open(_ pullRequest: UpdatePullRequest) -> Bool {
        guard LinkPolicy.allows(pullRequest.webURL, host: host) else { return false }
        links.open(pullRequest.webURL)
        return true
    }

    @discardableResult
    func openSelection() -> Bool {
        guard let pullRequest = visibleRows.first(where: { $0.id == selection }) else { return false }
        return open(pullRequest)
    }

    @discardableResult
    func copyLink(of pullRequest: UpdatePullRequest) -> Bool {
        guard LinkPolicy.allows(pullRequest.webURL, host: host) else { return false }
        links.copy(pullRequest.webURL)
        return true
    }
}
