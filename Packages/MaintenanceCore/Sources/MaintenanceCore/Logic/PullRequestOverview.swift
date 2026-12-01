/// Everything the menu bar item and the list show for one fetched list.
public struct PullRequestOverview: Hashable, Sendable {
    /// The rows of the list, grouped and sorted. Pull requests that an agent pull request replaces are
    /// not among them; they are in `superseded`.
    public let groups: [RepositoryGroup]
    /// The menu bar counter (F5). Replaced pull requests do not count.
    public let counter: Int
    /// All rows, including drafts and approved ones.
    public let totalCount: Int
    /// Still-open pull requests that an agent pull request replaces, by that agent pull request.
    public let superseded: [PullRequestID: [UpdatePullRequest]]

    /// - Parameters:
    ///   - ignoreList: Hidden repositories and packages. They are not shown and do not count (F10).
    ///   - filter: Narrows the list on screen. The counter and the total stay as they are (F6). An agent
    ///     pull request stays on screen when the filter matches one of the pull requests it replaces.
    public init(
        pullRequests: [UpdatePullRequest],
        ignoring ignoreList: IgnoreList = .empty,
        filter: ListFilter = .none
    ) {
        let visible = ignoreList.visible(pullRequests)
        let folding = SupersedeFolding(visible)
        let shown =
            filter.isEmpty
            ? folding.pullRequests
            : folding.pullRequests.filter { row in
                filter.matches(row) || folding.superseded[row.id]?.contains(where: filter.matches) == true
            }
        groups = RepositoryGroup.grouping(shown)
        counter = ReviewCounter.count(folding.pullRequests)
        totalCount = folding.pullRequests.count
        superseded = folding.superseded
        unfiltered = PullRequestOrder.sorted(visible)
    }

    /// Every visible pull request, whatever the filter says, replaced ones included. Notifications and
    /// the attention state use it, so a replaced security update still notifies and still asks for attention.
    public let unfiltered: [UpdatePullRequest]

    /// How many pull requests the filter lets through.
    public var shownCount: Int { groups.reduce(0) { $0 + $1.pullRequests.count } }

    public static let empty = PullRequestOverview(pullRequests: [])

    /// True when a security update, a pull request with failed CI or an agent pull request with a warning
    /// is in the list. The menu bar item shows its attention state then.
    public var needsAttention: Bool {
        unfiltered.contains { $0.isSecurity || $0.ci == .failing || $0.agent?.isWarning == true }
    }

    /// The pull requests on screen, in list order.
    public var pullRequests: [UpdatePullRequest] { groups.flatMap(\.pullRequests) }
}
