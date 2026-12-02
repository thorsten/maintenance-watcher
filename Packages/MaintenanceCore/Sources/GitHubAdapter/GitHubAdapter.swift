import AdapterSupport
import Foundation
import MaintenanceCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The GitHub adapter. All knowledge about GitHub lives in this target.
///
/// It reads with GraphQL queries only and has no write path. A refresh takes two steps: a light search
/// per owner finds the dependency updates, then their details are fetched by id (ADR 0013).
public struct GitHubAdapter: PlatformAdapter, RateLimitReporting, OwnerDiscovering, DiagnosticsReporting {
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
        /// Requests that may be in flight at the same time, whatever part of a refresh sends them.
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
        client = GraphQLClient(
            host: host, tokenProvider: tokenProvider, session: session,
            maxConcurrentRequests: limits.maxConcurrentRequests, now: now)
        notes = Notes()
    }

    public func checkAuth() async throws -> AccountInfo {
        let viewer = try await client.run(Queries.viewer, as: ViewerPayload.self).payload.viewer
        return AccountInfo(login: viewer.login, displayName: viewer.name)
    }

    /// The account and every organisation it is a member of, the account first.
    public func discoverOwners() async throws -> [String] {
        let viewer = try await client.run(Queries.viewer, as: ViewerPayload.self).payload.viewer
        return [viewer.login] + (viewer.organizations?.nodes ?? []).compactMap { $0?.login }
    }

    /// The scopes of the token, as GitHub reported them with the last answer. `nil` for fine-grained tokens.
    public func tokenScopes() async -> [String]? {
        await client.tokenScopes
    }

    public func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        var diagnostics = Diagnostics()
        let startCount = await client.requestCount

        // Step one: find the dependency updates among all open pull requests.
        let found = try await candidates(in: scope, diagnostics: &diagnostics)

        // Step two: their details, a batch at a time. The alerts of their repositories are read meanwhile.
        // The comments of agent-prepared pull requests too; the agent's status comment is among them.
        async let alerts = linkedSecurityAlerts(in: found.repositories)
        async let statusComments = agentComments(of: found.agentIDs)
        var snapshots = try await snapshots(of: found.ids, diagnostics: &diagnostics)
        let (linked, readable) = await alerts
        let statuses = await statusComments
        let comments = statuses.comments
        diagnostics.securityAlertsReadable = readable
        diagnostics.agentCommentsReadable = statuses.readable
        diagnostics.partialErrors += statuses.partialErrors
        for index in snapshots.indices {
            let snapshot = snapshots[index]
            let id = PullRequestID(platform: .gitHub, repository: snapshot.repository, number: snapshot.number)
            snapshots[index].hasLinkedSecurityAlert = linked.contains(id)
            snapshots[index].comments = comments[id] ?? []
        }
        let updates = PullRequestClassifier.classify(snapshots, rules: rules)

        diagnostics.updatePullRequests = updates.count
        diagnostics.agentPullRequests = updates.count { $0.origin == .agent }
        diagnostics.agentStatusComments = updates.count { $0.agent?.result != nil }
        diagnostics.requestCount = await client.requestCount - startCount
        diagnostics.tokenCanWrite = TokenScopes.canWrite(await client.tokenScopes)
        await notes.store(diagnostics)
        return updates
    }

    /// The ids of the dependency updates among all open pull requests of the scope, and their repositories.
    /// It tells the agent-prepared ones apart, because only their comments are read.
    private func candidates(
        in scope: Scope,
        diagnostics: inout Diagnostics
    ) async throws -> Candidates {
        let searches = try await searches(for: scope, diagnostics: &diagnostics)
        var ids: [String] = []
        var agentIDs: [String] = []
        var repositories: [RepositoryKey] = []
        var seen: Set<String> = []
        for result in try await concurrently(searches, limit: limits.maxConcurrentRequests, allPages(of:)) {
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
                guard let origin else { continue }
                ids.append(candidate.id)
                // A status comment can fold pull requests away and raise a warning. Anyone can open a pull
                // request from a fork under an agent's branch name, so only a branch in the repository
                // itself gets its comments read. Without the answer it counts as a fork.
                if origin == .agent, candidate.isCrossRepository == false {
                    agentIDs.append(candidate.id)
                }
                let key = RepositoryKey(owner: candidate.repository.owner.login, name: candidate.repository.name)
                if !repositories.contains(key) {
                    repositories.append(key)
                }
            }
        }
        return Candidates(ids: ids, agentIDs: agentIDs, repositories: repositories)
    }

    struct Candidates: Sendable {
        var ids: [String]
        /// The agent-prepared ones among `ids` whose comments are read: those not from a fork.
        var agentIDs: [String]
        var repositories: [RepositoryKey]
    }

    /// Everything the adapter reads about the pull requests with these ids, in the order of the ids.
    private func snapshots(of ids: [String], diagnostics: inout Diagnostics) async throws -> [PullRequestSnapshot] {
        let batches = stride(from: 0, to: ids.count, by: limits.detailBatchSize).map {
            Array(ids[$0..<min($0 + limits.detailBatchSize, ids.count)])
        }
        var snapshots: [PullRequestSnapshot] = []
        for result in try await concurrently(batches, limit: limits.maxConcurrentRequests, details(of:)) {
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
    public func refreshDiagnostics() async -> RefreshDiagnostics? {
        await notes.diagnostics
    }

    /// The same under its earlier name.
    public func lastDiagnostics() async -> RefreshDiagnostics? {
        await notes.diagnostics
    }

    public typealias Diagnostics = RefreshDiagnostics

    private actor Notes {
        var diagnostics: Diagnostics?

        func store(_ diagnostics: Diagnostics) {
            self.diagnostics = diagnostics
        }
    }
}
