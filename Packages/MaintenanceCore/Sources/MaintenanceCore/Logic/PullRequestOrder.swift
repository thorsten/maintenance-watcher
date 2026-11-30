/// The order of the list (F4): security first, then agent-prepared, then CI green, then age, oldest first.
public enum PullRequestOrder {
    public static func areInIncreasingOrder(_ lhs: UpdatePullRequest, _ rhs: UpdatePullRequest) -> Bool {
        if lhs.isSecurity != rhs.isSecurity { return lhs.isSecurity }
        let lhsAgent = lhs.origin == .agent
        let rhsAgent = rhs.origin == .agent
        if lhsAgent != rhsAgent { return lhsAgent }
        let lhsGreen = lhs.ci == .passing
        let rhsGreen = rhs.ci == .passing
        if lhsGreen != rhsGreen { return lhsGreen }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        // Equal on every rule: keep the order stable across refreshes.
        if lhs.repository.fullName != rhs.repository.fullName {
            return lhs.repository.fullName.lowercased() < rhs.repository.fullName.lowercased()
        }
        return lhs.number < rhs.number
    }

    public static func sorted(_ pullRequests: [UpdatePullRequest]) -> [UpdatePullRequest] {
        pullRequests.sorted(by: areInIncreasingOrder)
    }
}
