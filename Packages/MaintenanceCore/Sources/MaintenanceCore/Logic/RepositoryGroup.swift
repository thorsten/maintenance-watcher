/// The pull requests of one repository, as the list shows them.
public struct RepositoryGroup: Identifiable, Hashable, Sendable {
    public let repository: RepositoryRef
    public let pullRequests: [UpdatePullRequest]

    public init(repository: RepositoryRef, pullRequests: [UpdatePullRequest]) {
        self.repository = repository
        self.pullRequests = pullRequests
    }

    public var id: RepositoryRef { repository }

    /// The group's share of the menu bar counter.
    public var needsReviewCount: Int { ReviewCounter.count(pullRequests) }

    /// Groups pull requests by repository. Groups and their pull requests keep the order of first appearance.
    public static func grouping(_ pullRequests: [UpdatePullRequest]) -> [RepositoryGroup] {
        var order: [RepositoryRef] = []
        var byRepository: [RepositoryRef: [UpdatePullRequest]] = [:]
        for pullRequest in pullRequests {
            if byRepository[pullRequest.repository] == nil {
                order.append(pullRequest.repository)
            }
            byRepository[pullRequest.repository, default: []].append(pullRequest)
        }
        return order.map { RepositoryGroup(repository: $0, pullRequests: byRepository[$0] ?? []) }
    }
}
