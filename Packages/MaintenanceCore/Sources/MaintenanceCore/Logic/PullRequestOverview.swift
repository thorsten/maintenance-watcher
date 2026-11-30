/// Everything the menu bar item and the list show for one fetched list.
public struct PullRequestOverview: Hashable, Sendable {
    /// The visible pull requests, grouped and sorted.
    public let groups: [RepositoryGroup]
    /// The menu bar counter (F5).
    public let counter: Int
    /// All visible pull requests, including drafts and approved ones.
    public let totalCount: Int

    public init(pullRequests: [UpdatePullRequest], ignoring ignoreList: IgnoreList = .empty) {
        let visible = ignoreList.visible(pullRequests)
        groups = RepositoryGroup.grouping(visible)
        counter = ReviewCounter.count(visible)
        totalCount = visible.count
    }

    public static let empty = PullRequestOverview(pullRequests: [])

    /// The visible pull requests in list order.
    public var pullRequests: [UpdatePullRequest] { groups.flatMap(\.pullRequests) }
}
