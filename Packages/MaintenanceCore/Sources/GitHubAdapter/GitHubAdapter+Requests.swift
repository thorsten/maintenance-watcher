import Foundation
import MaintenanceCore

// The requests of a refresh: which searches to run, and how pages and batches are fetched.
extension GitHubAdapter {
    // MARK: Searches

    /// The search strings of a refresh: one per owner, plus one for all extra repositories.
    func searches(for scope: Scope, diagnostics: inout Diagnostics) async throws -> [String] {
        var owners = scope.owners
        if owners.isEmpty {
            let result = try await client.run(Queries.viewer, as: ViewerPayload.self)
            diagnostics.partialErrors += result.partialErrors
            let viewer = result.payload.viewer
            owners = [viewer.login] + (viewer.organizations?.nodes ?? []).compactMap { $0?.login }
        }
        let excluded = Set(scope.excludedOwners.map { $0.lowercased() })
        owners = owners.filter { Mapping.isValidOwner($0) && !excluded.contains($0.lowercased()) }
        diagnostics.owners = owners

        let base = scope.includeArchived ? "is:pr is:open" : "is:pr is:open archived:false"
        var searches = owners.map { "\(base) user:\($0)" }
        let extras = scope.extraRepositories
            .filter { $0.host.lowercased() == host.lowercased() }
            .filter { Mapping.isValidOwner($0.owner) && Mapping.isValidRepositoryName($0.name) }
            .filter { !owners.map { $0.lowercased() }.contains($0.owner.lowercased()) }
        if !extras.isEmpty {
            searches.append(base + extras.map { " repo:\($0.owner)/\($0.name)" }.joined())
        }
        return searches
    }

    // MARK: Requests

    struct Fetched<Node: Sendable>: Sendable {
        var nodes: [Node] = []
        var skipped = 0
        var partialErrors: [String] = []
    }

    /// Runs `work` for every input, a few at a time, and returns the results in the order of the inputs.
    func concurrently<Input: Sendable, Output: Sendable>(
        _ inputs: [Input],
        _ work: @escaping @Sendable (Input) async throws -> Output
    ) async throws -> [Output] {
        var results: [Int: Output] = [:]
        for start in stride(from: 0, to: inputs.count, by: limits.maxConcurrentRequests) {
            let indices = start..<min(start + limits.maxConcurrentRequests, inputs.count)
            try await withThrowingTaskGroup(of: (Int, Output).self) { group in
                for index in indices {
                    group.addTask { (index, try await work(inputs[index])) }
                }
                for try await (index, result) in group {
                    results[index] = result
                }
            }
        }
        return inputs.indices.compactMap { results[$0] }
    }

    func allPages(of search: String) async throws -> Fetched<CandidateNode> {
        var result = Fetched<CandidateNode>()
        var cursor: String?
        var size = limits.searchPageSize
        // GitHub's search returns at most 1000 results; the bound also ends a loop on a repeated cursor.
        for _ in 0..<GitHubAdapter.maxPagesPerSearch {
            let variables: [String: GraphQLValue] = [
                "searchQuery": .string(search),
                "after": cursor.map(GraphQLValue.string) ?? .null,
            ]
            let page: (payload: CandidatesPayload, partialErrors: [String])
            do {
                page = try await client.run(
                    Queries.candidates, variables: variables.merging(["first": .int(size)]) { $1 })
            } catch AdapterError.network where size > 1 {
                // A page can run into GitHub's timeout. One more try with half the page.
                size = max(size / 2, 1)
                page = try await client.run(
                    Queries.candidates, variables: variables.merging(["first": .int(size)]) { $1 })
            }
            result.partialErrors += page.partialErrors
            let search = page.payload.search
            for node in search.nodes ?? [] {
                if let value = node?.value {
                    result.nodes.append(value)
                } else {
                    result.skipped += 1
                }
            }
            guard search.pageInfo.hasNextPage, let next = search.pageInfo.endCursor, next != cursor else { break }
            cursor = next
        }
        return result
    }

    func details(of ids: [String]) async throws -> Fetched<PullRequestNode> {
        let variables: [String: GraphQLValue] = ["ids": .strings(ids)]
        let page: (payload: DetailsPayload, partialErrors: [String])
        do {
            page = try await client.run(Queries.details, variables: variables)
        } catch AdapterError.network {
            page = try await client.run(Queries.details, variables: variables)
        }
        var result = Fetched<PullRequestNode>()
        for node in page.payload.nodes ?? [] {
            guard let node else {
                // Closed or merged since step one. GitHub reports it as an error next to the data; that is
                // expected here and not worth a diagnostics line.
                continue
            }
            if let value = node.value {
                result.nodes.append(value)
            } else {
                result.skipped += 1
            }
        }
        if (page.payload.nodes ?? []).allSatisfy({ $0 != nil }) {
            result.partialErrors = page.partialErrors
        }
        return result
    }

    static let maxPagesPerSearch = 100
}
