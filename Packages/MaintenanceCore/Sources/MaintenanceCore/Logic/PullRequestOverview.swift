/// Everything the menu bar item and the list show for one fetched list.
public struct PullRequestOverview: Hashable, Sendable {
    /// The visible pull requests, grouped and sorted.
    public let groups: [RepositoryGroup]
    /// The menu bar counter (F5).
    public let counter: Int
    /// All visible pull requests, including drafts and approved ones.
    public let totalCount: Int

    /// - Parameters:
    ///   - ignoreList: Hidden repositories and packages. They are not shown and do not count (F10).
    ///   - filter: Narrows the list on screen. The counter and the total stay as they are (F6).
    public init(
        pullRequests: [UpdatePullRequest],
        ignoring ignoreList: IgnoreList = .empty,
        filter: ListFilter = .none
    ) {
        let visible = ignoreList.visible(pullRequests)
        groups = RepositoryGroup.grouping(filter.apply(to: visible))
        counter = ReviewCounter.count(visible)
        totalCount = visible.count
        unfiltered = PullRequestOrder.sorted(visible)
    }

    /// Every visible pull request, whatever the filter says. Notifications and the attention state use it.
    public let unfiltered: [UpdatePullRequest]

    /// How many pull requests the filter lets through.
    public var shownCount: Int { groups.reduce(0) { $0 + $1.pullRequests.count } }

    public static let empty = PullRequestOverview(pullRequests: [])

    /// True when a security update or a pull request with failed CI is in the list. The menu bar item
    /// shows its attention state then.
    public var needsAttention: Bool {
        unfiltered.contains { $0.isSecurity || $0.ci == .failing }
    }

    /// The pull requests on screen, in list order.
    public var pullRequests: [UpdatePullRequest] { groups.flatMap(\.pullRequests) }
}
