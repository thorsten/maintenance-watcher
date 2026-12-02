import AdapterSupport
import Foundation
import MaintenanceCore

extension GitHubAdapter {
    // MARK: Security alerts

    struct RepositoryKey: Hashable, Sendable {
        var owner: String
        var name: String
    }

    /// The pull requests that an open Dependabot alert links to, and whether every repository's alerts
    /// could be read (`nil` when there was nothing to read). Never fails a refresh: when the alerts cannot
    /// be read, the result is empty and the `security` label remains as the fallback.
    func linkedSecurityAlerts(in repositories: [RepositoryKey]) async -> (Set<PullRequestID>, Bool?) {
        guard !repositories.isEmpty else { return ([], nil) }
        let batches = stride(from: 0, to: repositories.count, by: GitHubAdapter.alertBatchSize).map {
            Array(repositories[$0..<min($0 + GitHubAdapter.alertBatchSize, repositories.count)])
        }
        let results = try? await concurrently(batches, limit: limits.maxConcurrentRequests) { batch in
            await alerts(of: batch)
        }
        var linked: Set<PullRequestID> = []
        var readable = results != nil
        for (ids, batchReadable) in results ?? [] {
            linked.formUnion(ids)
            readable = readable && batchReadable
        }
        return (linked, readable)
    }

    func alerts(of batch: [RepositoryKey]) async -> (Set<PullRequestID>, Bool) {
        var variables: [String: GraphQLValue] = [:]
        for (index, repository) in batch.enumerated() {
            variables["owner\(index)"] = .string(repository.owner)
            variables["name\(index)"] = .string(repository.name)
        }
        guard
            let result = try? await client.run(
                Queries.securityAlerts(count: batch.count), variables: variables, as: AlertsPayload.self
            )
        else { return ([], false) }

        var linked: Set<PullRequestID> = []
        var readable = result.partialErrors.isEmpty
        for (index, repository) in batch.enumerated() {
            guard let alerts = result.payload.repositories[index]?.vulnerabilityAlerts?.nodes else {
                readable = false
                continue
            }
            for number in alerts.compactMap({ $0?.dependabotUpdate?.pullRequest?.number }) {
                linked.insert(
                    PullRequestID(
                        platform: .gitHub, host: host, owner: repository.owner, repository: repository.name,
                        number: number
                    )
                )
            }
        }
        return (linked, readable)
    }

    static let alertBatchSize = 25
}
