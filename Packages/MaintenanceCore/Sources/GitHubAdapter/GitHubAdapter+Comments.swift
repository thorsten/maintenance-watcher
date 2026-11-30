import Foundation
import MaintenanceCore

extension GitHubAdapter {
    // MARK: Agent status comments

    /// The comments of the agent-prepared pull requests with these ids, by pull request, and whether they
    /// could be read (`nil` when there was nothing to read). Never fails a refresh: without the comments
    /// an agent pull request is simply shown without a status (agent convention, level 1).
    func agentComments(of ids: [String]) async -> ([PullRequestID: [PullRequestComment]], Bool?) {
        guard !ids.isEmpty else { return ([:], nil) }
        let batches = stride(from: 0, to: ids.count, by: limits.detailBatchSize).map {
            Array(ids[$0..<min($0 + limits.detailBatchSize, ids.count)])
        }
        let results = try? await concurrently(batches) { batch in await comments(of: batch) }
        var byPullRequest: [PullRequestID: [PullRequestComment]] = [:]
        var readable = results != nil
        for (found, batchReadable) in results ?? [] {
            byPullRequest.merge(found) { first, _ in first }
            readable = readable && batchReadable
        }
        return (byPullRequest, readable)
    }

    func comments(of ids: [String]) async -> ([PullRequestID: [PullRequestComment]], Bool) {
        guard
            let result = try? await client.run(
                Queries.agentComments, variables: ["ids": .strings(ids)], as: CommentsPayload.self
            )
        else { return ([:], false) }

        var byPullRequest: [PullRequestID: [PullRequestComment]] = [:]
        for node in (result.payload.nodes ?? []).compactMap({ $0?.value }) {
            let id = PullRequestID(
                platform: .gitHub, host: host, owner: node.repository.owner.login, repository: node.repository.name,
                number: node.number
            )
            byPullRequest[id] = (node.comments?.nodes ?? []).compactMap { $0?.value }.map {
                // A deleted account has no author; such a comment can never be the agent's.
                PullRequestComment(author: $0.author?.login ?? "", body: $0.body ?? "", updatedAt: $0.updatedAt)
            }
        }
        return (byPullRequest, true)
    }
}
