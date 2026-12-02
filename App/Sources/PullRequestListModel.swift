import Foundation
import MaintenanceCore
import Observation

/// What the menu bar item shows besides the counter.
enum MenuBarStatus: Equatable {
    case normal
    /// A security update or a pull request with failed CI is in the list.
    case attention
    /// The last refresh of at least one account failed.
    case error
    case refreshing
}

/// What the model needs to know about one configured account.
struct ConfiguredAccount: Sendable {
    var id: AccountID
    var host: String
    /// `host`, with the login in brackets when it is set.
    var displayName: String
    /// Platform, host and login without case: while it stays the same, the account's list stays.
    var identity: String
    var source: AccountSource
    /// False when the account cannot use `gh`; a refused token is then worded for the keychain.
    var usesCLI = true
    /// The first path segment every link of this account starts with: the organisation of an Azure DevOps account.
    /// Nil when the host alone decides.
    var linkPathPrefix: String?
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
    /// When the stalest list on screen was fetched. After a restart this is the age of the cached lists.
    private(set) var lastRefresh: Date?
    private(set) var isRefreshing = false

    /// The configured accounts, in order.
    private(set) var accounts: [ConfiguredAccount]
    /// The last state of each configured account.
    private(set) var states: [AccountID: AccountState] = [:]
    /// Accounts whose last pass failed, in account order.
    private(set) var failures: [AccountsOverview.Failure] = []

    /// Repository groups the owner has collapsed.
    private(set) var collapsed: Set<RepositoryRef> = []
    /// Grouped updates whose packages are shown.
    private(set) var expanded: Set<PullRequestID> = []
    /// The row the keyboard is on.
    private(set) var selection: PullRequestID?

    let isMock: Bool
    var refreshInterval = RefreshPolicy.defaultInterval
    var refreshesOnWake = true
    /// The language of every text the model hands out.
    var strings = Strings.english
    /// Hidden repositories and packages (F10).
    var ignoreList = IgnoreList.empty { didSet { if ignoreList != oldValue { present() } } }
    /// What the owner wants to see of the list (F6).
    var filter = ListFilter.none { didSet { if filter != oldValue { present() } } }
    var enabledNotificationKinds = Set(NotificationEvent.Kind.allCases)

    /// The lists of all accounts merged, before the ignore list and the filter.
    private var pullRequests: [UpdatePullRequest] = []
    /// The running refresh, held here so that it outlives the task that asked for it.
    private var pass: Task<Void, Never>?
    /// Set when a refresh was asked for during a pass: the pass runs once more.
    private var followUp = false
    private let cache: any ListCaching
    let links: any LinkOpening
    private let ledgerStore: any LedgerStoring
    private let notifier: any NotificationPosting
    private let logger: any EventLogging
    let now: @Sendable () -> Date

    init(
        accounts: [ConfiguredAccount],
        isMock: Bool = false,
        cache: any ListCaching = NoListCache(),
        links: any LinkOpening = NoLinkOpener(),
        ledgerStore: any LedgerStoring = NoLedgerStore(),
        notifier: any NotificationPosting = NoNotifier(),
        logger: any EventLogging = NoLogger(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.accounts = accounts
        self.isMock = isMock
        self.cache = cache
        self.links = links
        self.ledgerStore = ledgerStore
        self.notifier = notifier
        self.logger = logger
        self.now = now
        let configured = Set(accounts.map(\.id))
        states = cache.load().filter { configured.contains($0.key) }
        show()
    }

    /// One account named `.primary`: tests and previews.
    convenience init(
        adapter: any PlatformAdapter,
        isMock: Bool = false,
        host: String = "github.com",
        scope: Scope = .default,
        cache: any ListCaching = NoListCache(),
        links: any LinkOpening = NoLinkOpener(),
        ledgerStore: any LedgerStoring = NoLedgerStore(),
        notifier: any NotificationPosting = NoNotifier(),
        logger: any EventLogging = NoLogger(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        let account = ConfiguredAccount(
            id: .primary, host: host, displayName: host,
            identity: AppSettings.Account(id: .primary, host: host).identity,
            source: AccountSource(id: .primary, adapter: adapter, scope: scope)
        )
        self.init(
            accounts: [account], isMock: isMock, cache: cache, links: links, ledgerStore: ledgerStore,
            notifier: notifier, logger: logger, now: now
        )
    }

    var status: MenuBarStatus {
        if isRefreshing { return .refreshing }
        if !failures.isEmpty { return .error }
        return needsAttention ? .attention : .normal
    }

    /// Fetches the lists of all accounts and returns when no pass is running any more. The pass belongs to
    /// the model: cancelling the caller does not cancel it. A refresh asked for while a pass runs makes it run
    /// once more after that pass, so an account that was edited meanwhile is asked too.
    func refresh() async {
        if let pass {
            followUp = true
            await pass.value
            return
        }
        isRefreshing = true
        let task = Task { [self] in
            repeat {
                followUp = false
                await runPass()
            } while followUp
            isRefreshing = false
            pass = nil
        }
        pass = task
        await task.value
    }

    /// One pass over all accounts. A failed account keeps its last list and is named in `failures` (F11). A
    /// result is kept only for an account that is still configured as it was when the pass began.
    private func runPass() async {
        let started = now()
        logger.log(.refreshStarted)

        let asked = accounts
        let previous = states
        let result = await AccountRefresh.run(asked.map(\.source), previous: previous, now: now)

        var succeeded = false
        for account in asked where isUnchanged(account) {
            guard let state = result[account.id] else { continue }
            states[account.id] = state
            succeeded = succeeded || state.error == nil
        }
        let merged = show(previous: previous)
        logProblems(of: asked)
        // Errors are not stored, so a failed pass writes the kept lists with their original times.
        cache.save(states)
        guard succeeded else { return }
        let overview = present()
        logger.log(
            .refreshFinished(
                updates: overview.totalCount, counter: overview.counter, seconds: now().timeIntervalSince(started)
            )
        )
        await notify(about: overview, silent: merged.firstSeen)
    }

    /// Other accounts, adapters or scopes, after the settings changed. The state of an account that is gone,
    /// or whose identity (platform, host, login) changed, is dropped at once, also from the cache; every other
    /// list stays until the next refresh.
    func reconfigure(accounts: [ConfiguredAccount]) {
        let identities = Dictionary(
            self.accounts.map { ($0.id, $0.identity) }, uniquingKeysWith: { first, _ in first })
        let kept = Set(accounts.filter { identities[$0.id] == $0.identity }.map(\.id))
        self.accounts = accounts
        let remaining = states.filter { kept.contains($0.key) }
        if remaining.count != states.count {
            states = remaining
            cache.save(states)
        }
        show()
    }

    /// True when `account` is still configured with the same id, identity and scope.
    private func isUnchanged(_ account: ConfiguredAccount) -> Bool {
        accounts.contains {
            $0.id == account.id && $0.identity == account.identity && $0.source.scope == account.source.scope
        }
    }

    /// Merges the states of all accounts and shows the result.
    @discardableResult
    private func show(previous: [AccountID: AccountState] = [:]) -> AccountsOverview {
        let overview = AccountsOverview(order: accounts.map(\.id), states: states, previous: previous)
        pullRequests = overview.pullRequests
        failures = overview.failures
        lastRefresh = overview.oldestFetch
        present()
        return overview
    }

    /// Logs each asked account that failed or runs low on budget, by its position, never by host or login.
    private func logProblems(of asked: [ConfiguredAccount]) {
        let askedIDs = Set(asked.map(\.id))
        for (index, account) in accounts.enumerated() where askedIDs.contains(account.id) {
            guard let state = states[account.id] else { continue }
            if let error = state.error {
                logger.log(.refreshFailed(account: index + 1, error))
            }
            if let rateLimit = state.rateLimit, rateLimit.isLow {
                logger.log(.rateLimitLow(account: index + 1, remaining: rateLimit.remaining))
            }
        }
    }

    /// Applies the ignore list and the filter to the merged list and shows the result.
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
    /// filter does not silence anything. The first list of an account is recorded without notifying.
    private func notify(about overview: PullRequestOverview, silent: Set<PullRequestID>) async {
        let result = ChangeDetector.detect(
            current: overview.unfiltered, ledger: ledgerStore.load(), enabledKinds: enabledNotificationKinds,
            silent: silent
        )
        ledgerStore.save(result.ledger)
        // A link that the policy would not open is not put into a notification either.
        let contents = result.events
            .filter { allowsLink(of: $0.pullRequest) }
            .map { NotificationContent($0, strings: strings) }
        guard !contents.isEmpty else { return }
        await notifier.post(contents)
        logger.log(.notificationsPosted(contents.count))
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
}
