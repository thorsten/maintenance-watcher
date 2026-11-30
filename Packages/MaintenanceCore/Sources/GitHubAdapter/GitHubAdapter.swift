import Foundation
import MaintenanceCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The GitHub adapter. All knowledge about GitHub lives in this target.
///
/// It reads with GraphQL queries only and has no write path. A refresh takes two steps: a light search
/// per owner finds the dependency updates, then their details are fetched by id (ADR 0013).
public struct GitHubAdapter: PlatformAdapter, RateLimitReporting {
    public static let defaultHost = "github.com"

    public let platform: Platform = .gitHub
    public let host: String
    public let rules: ClassificationRules
    let limits: Limits
    let client: GraphQLClient
    private let notes: Notes

    /// How much the adapter asks for at once. The defaults come from measurements (ADR 0013).
    public struct Limits: Hashable, Sendable {
        /// Pull requests per page of the light search.
        public var searchPageSize: Int
        /// Pull requests per details request.
        public var detailBatchSize: Int
        /// Requests that may run at the same time.
        public var maxConcurrentRequests: Int

        public init(searchPageSize: Int = 100, detailBatchSize: Int = 25, maxConcurrentRequests: Int = 6) {
            self.searchPageSize = min(max(searchPageSize, 1), 100)
            self.detailBatchSize = min(max(detailBatchSize, 1), 100)
            self.maxConcurrentRequests = max(maxConcurrentRequests, 1)
        }
    }

    /// - Parameters:
    ///   - host: `github.com` or the host of a GitHub Enterprise Server.
    ///   - tokenProvider: Called for every request. A thrown error or an empty token is reported as `.auth`.
    ///   - rules: The configurable part of the classification rules.
    ///   - session: The session to send requests with. Tests pass one with a stubbed `URLProtocol`.
    public init(
        host: String = GitHubAdapter.defaultHost,
        tokenProvider: @escaping TokenProvider,
        rules: ClassificationRules = .default,
        session: URLSession = .shared,
        limits: Limits = Limits(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.host = host
        self.rules = rules
        self.limits = limits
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

        // Step one: find the dependency updates among all open pull requests.
        let found = try await candidates(in: scope, diagnostics: &diagnostics)

        // Step two: their details, a batch at a time. The alerts of their repositories are read meanwhile.
        async let alerts = linkedSecurityAlerts(in: found.repositories)
        var snapshots = try await snapshots(of: found.ids, diagnostics: &diagnostics)
        let (linked, readable) = await alerts
        diagnostics.securityAlertsReadable = readable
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

    /// The ids of the dependency updates among all open pull requests of the scope, and their repositories.
    private func candidates(
        in scope: Scope,
        diagnostics: inout Diagnostics
    ) async throws -> (ids: [String], repositories: [RepositoryKey]) {
        let searches = try await searches(for: scope, diagnostics: &diagnostics)
        var ids: [String] = []
        var repositories: [RepositoryKey] = []
        var seen: Set<String> = []
        for result in try await concurrently(searches, allPages(of:)) {
            diagnostics.partialErrors += result.partialErrors
            diagnostics.skippedPullRequests += result.skipped
            for candidate in result.nodes where seen.insert(candidate.id).inserted {
                diagnostics.fetchedPullRequests += 1
                guard scope.includeForks || !candidate.repository.isFork else { continue }
                guard scope.includeArchived || !candidate.repository.isArchived else { continue }
                let origin = OriginClassifier.origin(
                    author: candidate.author?.login ?? "",
                    headBranch: candidate.headRefName,
                    labels: (candidate.labels?.nodes ?? []).compactMap { $0?.name },
                    title: candidate.title,
                    rules: rules
                )
                guard origin != nil else { continue }
                ids.append(candidate.id)
                let key = RepositoryKey(owner: candidate.repository.owner.login, name: candidate.repository.name)
                if !repositories.contains(key) {
                    repositories.append(key)
                }
            }
        }
        return (ids, repositories)
    }

    /// Everything the adapter reads about the pull requests with these ids, in the order of the ids.
    private func snapshots(of ids: [String], diagnostics: inout Diagnostics) async throws -> [PullRequestSnapshot] {
        let batches = stride(from: 0, to: ids.count, by: limits.detailBatchSize).map {
            Array(ids[$0..<min($0 + limits.detailBatchSize, ids.count)])
        }
        var snapshots: [PullRequestSnapshot] = []
        for result in try await concurrently(batches, details(of:)) {
            diagnostics.partialErrors += result.partialErrors
            diagnostics.skippedPullRequests += result.skipped
            for node in result.nodes {
                if let snapshot = Mapping.snapshot(from: node, host: host) {
                    snapshots.append(snapshot)
                } else {
                    diagnostics.skippedPullRequests += 1
                }
            }
        }
        return snapshots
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
        /// All open pull requests the search found, updates or not.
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

    private actor Notes {
        var diagnostics: Diagnostics?

        func store(_ diagnostics: Diagnostics) {
            self.diagnostics = diagnostics
        }
    }
}
