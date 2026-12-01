/// Folds bot pull requests under the agent pull request that replaces them (agent convention, level 2).
///
/// The agent closes what it replaces, so this is only a safety net: a replaced pull request that is still
/// open is shown under the agent's one and does not count. Only an agent pull request whose result is
/// `ready` folds: while it failed or needs attention, what it names still waits for review.
public struct SupersedeFolding: Hashable, Sendable {
    /// The rows of the list: everything that is not folded. An agent pull request that replaces an open
    /// security update is marked as a security update itself, so the warning does not disappear with it.
    public let pullRequests: [UpdatePullRequest]
    /// The folded pull requests, by the agent pull request they are shown under, in list order.
    public let superseded: [PullRequestID: [UpdatePullRequest]]

    public static let empty = SupersedeFolding([])

    /// Only pull requests from Dependabot or Renovate in the same repository are folded, and only by an
    /// agent pull request that reports `ready`. When two agent pull requests name the same one, the agent
    /// pull request with the lower number gets it.
    public init(_ pullRequests: [UpdatePullRequest]) {
        var byRepository: [RepositoryRef: [Int: UpdatePullRequest]] = [:]
        for pullRequest in pullRequests where pullRequest.origin == .dependabot || pullRequest.origin == .renovate {
            byRepository[pullRequest.repository, default: [:]][pullRequest.number] = pullRequest
        }

        var superseded: [PullRequestID: [UpdatePullRequest]] = [:]
        var folded: Set<PullRequestID> = []
        let agents =
            pullRequests
            .filter { $0.origin == .agent && $0.agent?.result == .ready && $0.agent?.supersedes.isEmpty == false }
            .sorted { $0.number < $1.number }
        for agent in agents {
            let replaced = (agent.agent?.supersedes ?? []).compactMap { byRepository[agent.repository]?[$0] }
                .filter { folded.insert($0.id).inserted }
            if !replaced.isEmpty {
                superseded[agent.id] = PullRequestOrder.sorted(replaced)
            }
        }

        self.superseded = superseded
        self.pullRequests = pullRequests.filter { !folded.contains($0.id) }.map { pullRequest in
            let replacesSecurity = superseded[pullRequest.id]?.contains(where: \.isSecurity) == true
            return replacesSecurity ? pullRequest.markedAsSecurity() : pullRequest
        }
    }
}

extension UpdatePullRequest {
    func markedAsSecurity() -> UpdatePullRequest {
        UpdatePullRequest(
            id: id, repository: repository, number: number, title: title, webURL: webURL, author: author,
            createdAt: createdAt, updatedAt: updatedAt, isDraft: isDraft, origin: origin, updates: updates,
            updateType: updateType, isSecurity: true, ci: ci, review: review, mergeable: mergeable, agent: agent
        )
    }
}
