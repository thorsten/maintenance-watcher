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
    /// Still-open pull requests that an agent pull request replaces, by that agent pull request. They are
    /// shown under it and do not count (agent convention, level 2).
    private(set) var superseded: [PullRequestID: [UpdatePullRequest]] = [:]
    /// The menu bar counter (F5).
    private(set) var counter = 0
    /// All visible update pull requests, including drafts and approved ones.
    private(set) var totalCount = 0
    /// How many of them the filter lets through.
    private(set) var shownCount = 0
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
    private(set) var host: String
    var refreshInterval = RefreshPolicy.defaultInterval
    var refreshesOnWake = true
    /// The language of every text the model hands out.
    var strings = Strings.english
    /// Hidden repositories and packages (F10).
    var ignoreList = IgnoreList.empty { didSet { if ignoreList != oldValue { present() } } }
    /// What the owner wants to see of the list (F6).
    var filter = ListFilter.none { didSet { if filter != oldValue { present() } } }
    var enabledNotificationKinds = Set(NotificationEvent.Kind.allCases)

    private(set) var adapter: any PlatformAdapter
    private(set) var scope: Scope
    /// The list as the adapter delivered it, before the ignore list and the filter.
    private var pullRequests: [UpdatePullRequest] = []
    private let cache: any ListCaching
    private let links: any LinkOpening
    private let ledgerStore: any LedgerStoring
    private let notifier: any NotificationPosting
    private let logger: any EventLogging
    private let now: () -> Date

    init(
        adapter: any PlatformAdapter,
        isMock: Bool = false,
        host: String = "github.com",
        scope: Scope = .default,
        cache: any ListCaching = NoListCache(),
        links: any LinkOpening = NoLinkOpener(),
        ledgerStore: any LedgerStoring = NoLedgerStore(),
        notifier: any NotificationPosting = NoNotifier(),
        logger: any EventLogging = NoLogger(),
        now: @escaping () -> Date = Date.init
    ) {
        self.adapter = adapter
        self.isMock = isMock
        self.host = host
        self.scope = scope
        self.cache = cache
        self.links = links
        self.ledgerStore = ledgerStore
        self.notifier = notifier
        self.logger = logger
        self.now = now
        if let cached = cache.load()[.primary] {
            pullRequests = cached.pullRequests
            present()
            lastRefresh = cached.fetchedAt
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
        let started = now()
        logger.log(.refreshStarted)

        do {
            pullRequests = try await adapter.listUpdatePullRequests(in: scope)
            let overview = present()
            lastRefresh = now()
            error = nil
            cache.save([.primary: AccountState(pullRequests: pullRequests, fetchedAt: now())])
            logger.log(
                .refreshFinished(
                    updates: overview.totalCount, counter: overview.counter, seconds: now().timeIntervalSince(started)
                )
            )
            await notify(about: overview)
        } catch let adapterError as AdapterError {
            error = adapterError
            logger.log(.refreshFailed(adapterError))
        } catch {
            // Never pass an unknown error's text on: it could carry request details.
            self.error = .unexpected("Unexpected error.")
            logger.log(.refreshFailed(.unexpected("")))
        }
        if let reporting = adapter as? any RateLimitReporting {
            rateLimit = await reporting.rateLimitStatus()
            if let rateLimit, rateLimit.isLow {
                logger.log(.rateLimitLow(remaining: rateLimit.remaining))
            }
        }
    }

    /// Another adapter, host or scope, after the settings changed. The list stays until the next refresh.
    func reconfigure(adapter: any PlatformAdapter, host: String, scope: Scope) {
        self.adapter = adapter
        self.host = host
        self.scope = scope
    }

    /// Applies the ignore list and the filter to the fetched list and shows the result.
    @discardableResult
    private func present() -> PullRequestOverview {
        let overview = PullRequestOverview(pullRequests: pullRequests, ignoring: ignoreList, filter: filter)
        groups = overview.groups
        superseded = overview.superseded
        counter = overview.counter
        totalCount = overview.totalCount
        shownCount = overview.shownCount
        needsAttention = overview.needsAttention
        let present = Set(overview.pullRequests.map(\.id))
        expanded.formIntersection(present)
        if let selection, !present.contains(selection) {
            self.selection = nil
        }
        return overview
    }

    /// Notifies about what changed since the last refresh (F9). Hidden pull requests never notify; a
    /// filter does not silence anything.
    private func notify(about overview: PullRequestOverview) async {
        let result = ChangeDetector.detect(
            current: overview.unfiltered, ledger: ledgerStore.load(), enabledKinds: enabledNotificationKinds
        )
        ledgerStore.save(result.ledger)
        // A link that the policy would not open is not put into a notification either.
        let contents = result.events
            .filter { LinkPolicy.allows($0.pullRequest.webURL, host: host) }
            .map { NotificationContent($0, strings: strings) }
        guard !contents.isEmpty else { return }
        await notifier.post(contents)
        logger.log(.notificationsPosted(contents.count))
    }

    /// Opens a link from a notification, if the policy allows it.
    func open(_ url: URL) {
        guard LinkPolicy.allows(url, host: host) else { return }
        links.open(url)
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

    /// True when the row has something to show under it: several packages, the agent's status, or pull
    /// requests folded under it.
    func canExpand(_ pullRequest: UpdatePullRequest) -> Bool {
        pullRequest.updates.count > 1 || pullRequest.agent?.hasDetails == true
            || superseded[pullRequest.id]?.isEmpty == false
    }

    func toggleExpanded(_ pullRequest: UpdatePullRequest) {
        guard canExpand(pullRequest) else { return }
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
