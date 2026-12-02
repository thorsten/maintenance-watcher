import AdapterSupport
import Foundation
import MaintenanceCore

extension GitHubAdapter {
    // MARK: Agent status comments

    struct AgentComments: Sendable {
        var comments: [PullRequestID: [PullRequestComment]] = [:]
        /// `nil` when there was nothing to read.
        var readable: Bool?
        var partialErrors: [String] = []
    }

    /// The comments of the agent-prepared pull requests with these ids, by pull request, and whether they
    /// could be read. Never fails a refresh: without the comments an agent pull request is simply shown
    /// without a status (agent convention, level 1).
    func agentComments(of ids: [String]) async -> AgentComments {
        guard !ids.isEmpty else { return AgentComments() }
        let batches = stride(from: 0, to: ids.count, by: limits.detailBatchSize).map {
            Array(ids[$0..<min($0 + limits.detailBatchSize, ids.count)])
        }
        let results = try? await concurrently(batches, limit: limits.maxConcurrentRequests) { batch in
            await comments(of: batch)
        }
        var all = AgentComments(readable: results != nil)
        for batch in results ?? [] {
            all.comments.merge(batch.comments) { first, _ in first }
            all.readable = all.readable == true && batch.readable == true
            all.partialErrors += batch.partialErrors
        }
        return all
    }

    func comments(of ids: [String]) async -> AgentComments {
        guard
            let result = try? await client.run(
                Queries.agentComments, variables: ["ids": .strings(ids)], as: CommentsPayload.self
            )
        else { return AgentComments(readable: false) }

        var batch = AgentComments(readable: true)
        let nodes = result.payload.nodes ?? []
        for node in nodes.compactMap({ $0?.value }) {
            let id = PullRequestID(
                platform: .gitHub, host: host, owner: node.repository.owner.login, repository: node.repository.name,
                number: node.number
            )
            guard let comments = node.comments?.nodes else {
                // The pull request is there, its comments are not: the token may not read them.
                batch.readable = false
                continue
            }
            batch.comments[id] = comments.compactMap { $0?.value }.map {
                // A deleted account has no author; such a comment can never be the agent's.
                PullRequestComment(author: $0.author?.login ?? "", body: $0.body ?? "", updatedAt: $0.updatedAt)
            }
        }
        // A pull request closed since step one comes back as null with an error; that is expected, as in
        // the details. Any other error belongs in Diagnostics.
        if nodes.allSatisfy({ $0 != nil }) {
            batch.partialErrors = result.partialErrors
        }
        return batch
    }
}
