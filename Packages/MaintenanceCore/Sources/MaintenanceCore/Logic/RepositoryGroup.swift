/// The pull requests of one repository, as the list shows them.
public struct RepositoryGroup: Identifiable, Hashable, Sendable {
    public let repository: RepositoryRef
    /// Sorted by `PullRequestOrder` (F4).
    public let pullRequests: [UpdatePullRequest]

    public init(repository: RepositoryRef, pullRequests: [UpdatePullRequest]) {
        self.repository = repository
        self.pullRequests = pullRequests
    }

    public var id: RepositoryRef { repository }

    /// The group's share of the menu bar counter.
    public var needsReviewCount: Int { ReviewCounter.count(pullRequests) }

    /// Groups pull requests by repository.
    ///
    /// Within a group the order is F4. Groups are ordered by their first pull request with the same rules,
    /// so the most urgent repository comes first (ADR 0008).
    public static func grouping(_ pullRequests: [UpdatePullRequest]) -> [RepositoryGroup] {
        Dictionary(grouping: pullRequests, by: \.repository)
            .map { RepositoryGroup(repository: $0.key, pullRequests: PullRequestOrder.sorted($0.value)) }
            .sorted { lhs, rhs in
                guard let lhsFirst = lhs.pullRequests.first, let rhsFirst = rhs.pullRequests.first else {
                    return !lhs.pullRequests.isEmpty
                }
                return PullRequestOrder.areInIncreasingOrder(lhsFirst, rhsFirst)
            }
    }

    /// The repositories whose `owner/name` occurs on more than one host among these groups.
    ///
    /// Names compare without case, as the hosts do.
    public static func ambiguous(_ groups: [RepositoryGroup]) -> Set<RepositoryRef> {
        let byName = Dictionary(grouping: groups.map(\.repository)) { $0.fullName.lowercased() }
        let clashing = byName.values.filter { Set($0.map { $0.host.lowercased() }).count > 1 }
        return Set(clashing.joined())
    }
}
