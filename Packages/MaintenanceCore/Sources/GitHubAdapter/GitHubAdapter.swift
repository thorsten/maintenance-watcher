import Foundation
import MaintenanceCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The GitHub adapter. All knowledge about GitHub lives in this target.
///
/// It reads with GraphQL queries only: one for the account, one search per owner and page, and one for
/// security alerts. It has no write path.
public struct GitHubAdapter: PlatformAdapter, RateLimitReporting {
    public static let defaultHost = "github.com"

    public let platform: Platform = .gitHub
    public let host: String
    public let rules: ClassificationRules
    private let pageSize: Int
    private let maxConcurrentSearches: Int
    private let client: GraphQLClient
    private let notes: Notes

    /// - Parameters:
    ///   - host: `github.com` or the host of a GitHub Enterprise Server.
    ///   - tokenProvider: Called for every request. A thrown error or an empty token is reported as `.auth`.
    ///   - rules: The configurable part of the classification rules.
    ///   - session: The session to send requests with. Tests pass one with a stubbed `URLProtocol`.
    ///   - pageSize: Pull requests per search page. Larger pages run into GitHub's timeout (ADR 0011).
    ///   - maxConcurrentSearches: How many owners are searched at the same time.
    public init(
        host: String = GitHubAdapter.defaultHost,
        tokenProvider: @escaping TokenProvider,
        rules: ClassificationRules = .default,
        session: URLSession = .shared,
        pageSize: Int = 50,
        maxConcurrentSearches: Int = 4,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.host = host
        self.rules = rules
        self.pageSize = min(max(pageSize, 1), 100)
        self.maxConcurrentSearches = max(maxConcurrentSearches, 1)
        client = GraphQLClient(host: host, tokenProvider: tokenProvider, session: session, now: now)
        notes = Notes()
    }

    public func checkAuth() async throws -> AccountInfo {
        let viewer = try await client.run(Queries.viewer, as: ViewerPayload.self).payload.viewer
        return AccountInfo(login: viewer.login, displayName: viewer.name)
    }

    public func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        var diagnostics = Diagnostics()
        let startCount = await client.requestCount

        var snapshots: [PullRequestSnapshot] = []
        var seen: Set<PullRequestID> = []
        for result in try await run(searches(for: scope, diagnostics: &diagnostics)) {
            diagnostics.partialErrors += result.partialErrors
            diagnostics.skippedPullRequests += result.skipped
            for node in result.nodes {
                guard scope.includeForks || !node.repository.isFork else { continue }
                guard scope.includeArchived || !node.repository.isArchived else { continue }
                guard let snapshot = Mapping.snapshot(from: node, host: host) else {
                    diagnostics.skippedPullRequests += 1
                    continue
                }
                let id = PullRequestID(platform: .gitHub, repository: snapshot.repository, number: snapshot.number)
                if seen.insert(id).inserted {
                    snapshots.append(snapshot)
                }
            }
        }
        diagnostics.fetchedPullRequests = snapshots.count

        // Alerts are only read for repositories that have an update pull request at all.
        let candidates = PullRequestClassifier.classify(snapshots, rules: rules)
        let linked = await linkedSecurityAlerts(in: candidates.map(\.repository), diagnostics: &diagnostics)
        for index in snapshots.indices {
            let snapshot = snapshots[index]
            let id = PullRequestID(platform: .gitHub, repository: snapshot.repository, number: snapshot.number)
            snapshots[index].hasLinkedSecurityAlert = linked.contains(id)
        }
        let updates = PullRequestClassifier.classify(snapshots, rules: rules)

        diagnostics.updatePullRequests = updates.count
        diagnostics.requestCount = await client.requestCount - startCount
        diagnostics.tokenScopes = await client.tokenScopes
        await notes.store(diagnostics)
        return updates
    }

    public func rateLimitStatus() async -> RateLimitStatus? {
        await client.rateLimit
    }

    /// What the last refresh found out, for the Diagnostics panel. Contains no token and no pull request body.
    public func lastDiagnostics() async -> Diagnostics? {
        await notes.diagnostics
    }

    public struct Diagnostics: Hashable, Sendable {
        /// The owners that were searched.
        public var owners: [String] = []
        public var requestCount = 0
        public var fetchedPullRequests = 0
        public var updatePullRequests = 0
        /// Pull requests that were dropped because their data was malformed or pointed to another host.
        public var skippedPullRequests = 0
        /// `false` when the alerts could not be read; the `security` label is the fallback then.
        public var securityAlertsReadable: Bool?
        /// Messages of errors that GitHub sent together with data, for example for an organisation that
        /// requires single sign-on.
        public var partialErrors: [String] = []
        /// The scopes of a classic token, as GitHub reports them. `nil` for fine-grained tokens.
        public var tokenScopes: [String]?
    }

    // MARK: Searches

    /// The search strings of a refresh: one per owner, plus one for all extra repositories.
    private func searches(for scope: Scope, diagnostics: inout Diagnostics) async throws -> [String] {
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

    private struct SearchResult: Sendable {
        var nodes: [PullRequestNode] = []
        var skipped = 0
        var partialErrors: [String] = []
    }

    /// Runs the searches, a few at a time, and returns their results in the order of the searches.
    private func run(_ searches: [String]) async throws -> [SearchResult] {
        var results = [SearchResult](repeating: SearchResult(), count: searches.count)
        for start in stride(from: 0, to: searches.count, by: maxConcurrentSearches) {
            let indices = start..<min(start + maxConcurrentSearches, searches.count)
            try await withThrowingTaskGroup(of: (Int, SearchResult).self) { group in
                for index in indices {
                    group.addTask { (index, try await allPages(of: searches[index])) }
                }
                for try await (index, result) in group {
                    results[index] = result
                }
            }
        }
        return results
    }

    private func allPages(of search: String) async throws -> SearchResult {
        var result = SearchResult()
        var cursor: String?
        var size = pageSize
        // GitHub's search returns at most 1000 results; the bound also ends a loop on a repeated cursor.
        for _ in 0..<GitHubAdapter.maxPagesPerSearch {
            let page: (payload: SearchPayload, partialErrors: [String])
            do {
                page = try await searchPage(search, first: size, after: cursor)
            } catch AdapterError.network where size > 1 {
                // A large page can run into GitHub's timeout. One more try with half the page.
                size = max(size / 2, 1)
                page = try await searchPage(search, first: size, after: cursor)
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

    private func searchPage(
        _ search: String,
        first: Int,
        after cursor: String?
    ) async throws -> (payload: SearchPayload, partialErrors: [String]) {
        try await client.run(
            Queries.updatePullRequests,
            variables: [
                "searchQuery": .string(search),
                "first": .int(first),
                "after": cursor.map(GraphQLValue.string) ?? .null,
            ],
            as: SearchPayload.self
        )
    }

    private static let maxPagesPerSearch = 100

    // MARK: Security alerts

    /// The pull requests that an open Dependabot alert links to. Never fails a refresh: when the alerts
    /// cannot be read, the result is empty and the `security` label remains as the fallback.
    private func linkedSecurityAlerts(
        in repositories: [RepositoryRef],
        diagnostics: inout Diagnostics
    ) async -> Set<PullRequestID> {
        var unique: [RepositoryRef] = []
        for repository in repositories where !unique.contains(repository) {
            unique.append(repository)
        }
        guard !unique.isEmpty else { return [] }

        var linked: Set<PullRequestID> = []
        var readable = true
        for start in stride(from: 0, to: unique.count, by: GitHubAdapter.alertBatchSize) {
            let batch = Array(unique[start..<min(start + GitHubAdapter.alertBatchSize, unique.count)])
            var variables: [String: GraphQLValue] = [:]
            for (index, repository) in batch.enumerated() {
                variables["owner\(index)"] = .string(repository.owner)
                variables["name\(index)"] = .string(repository.name)
            }
            do {
                let result = try await client.run(
                    Queries.securityAlerts(count: batch.count), variables: variables, as: AlertsPayload.self
                )
                if !result.partialErrors.isEmpty { readable = false }
                for (index, repository) in batch.enumerated() {
                    guard let alerts = result.payload.repositories[index]?.vulnerabilityAlerts?.nodes else {
                        readable = false
                        continue
                    }
                    for number in alerts.compactMap({ $0?.dependabotUpdate?.pullRequest?.number }) {
                        linked.insert(PullRequestID(platform: .gitHub, repository: repository, number: number))
                    }
                }
            } catch {
                readable = false
            }
        }
        diagnostics.securityAlertsReadable = readable
        return linked
    }

    private static let alertBatchSize = 25

    private actor Notes {
        var diagnostics: Diagnostics?

        func store(_ diagnostics: Diagnostics) {
            self.diagnostics = diagnostics
        }
    }
}
