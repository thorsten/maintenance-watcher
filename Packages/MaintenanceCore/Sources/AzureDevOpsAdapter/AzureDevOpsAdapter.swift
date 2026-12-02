import AdapterSupport
import Foundation
import MaintenanceCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The Azure DevOps adapter. All knowledge about Azure DevOps lives in this target.
///
/// It reads with GET requests only and has no write path (`RESTClient` cannot send anything else). A refresh
/// reads the identity of the token, the Git repositories of the organisation, the active pull requests of
/// each project that is switched on, and for each update pull request its detail and policy evaluations; the
/// threads of agent-prepared pull requests come last (`docs/AZURE-DEVOPS-REQUESTS.md`).
///
/// UNCONFIRMED against a real organisation: the owner could not run the checks, so the shapes of the answers
/// come from Microsoft's reference alone (see `docs/AZURE-DEVOPS-REQUESTS.md`, "Unconfirmed assumptions").
public struct AzureDevOpsAdapter: PlatformAdapter, OwnerDiscovering, DiagnosticsReporting, RateLimitReporting {
    public let platform: Platform = .azureDevOps
    public static let host = RESTClient.host
    public let organization: String
    public let rules: ClassificationRules
    let limits: Limits
    let client: RESTClient
    private let lastRefresh = LastRefresh()

    /// How much the adapter asks for at once.
    public struct Limits: Hashable, Sendable {
        /// Pull requests per page of a project's list (`$top`).
        public var pullRequestPageSize: Int
        /// Pages read per project; a project that never stops answering new pages is named in Diagnostics.
        public var maxPagesPerProject: Int
        /// Requests that may be in flight at the same time, whatever part of a refresh sends them.
        public var maxConcurrentRequests: Int

        public init(pullRequestPageSize: Int = 100, maxPagesPerProject: Int = 50, maxConcurrentRequests: Int = 6) {
            self.pullRequestPageSize = max(pullRequestPageSize, 1)
            self.maxPagesPerProject = max(maxPagesPerProject, 1)
            self.maxConcurrentRequests = max(maxConcurrentRequests, 1)
        }
    }

    /// - Parameters:
    ///   - organization: The organisation's name; the address is `https://dev.azure.com/<organization>/`. An
    ///     invalid name fails every refresh with `.unexpected` before a request is sent.
    ///   - tokenProvider: Called for every request. A thrown error or an empty token is reported as `.auth`.
    ///   - rules: The configurable part of the classification rules.
    ///   - session: The session to send requests with. Tests pass one with a stubbed `URLProtocol`.
    public init(
        organization: String,
        tokenProvider: @escaping TokenProvider,
        rules: ClassificationRules = .default,
        session: URLSession = .shared,
        limits: Limits = Limits(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.organization = organization
        self.rules = rules
        self.limits = limits
        client = RESTClient(
            organization: organization, tokenProvider: tokenProvider, session: session,
            maxConcurrentRequests: limits.maxConcurrentRequests, now: now)
    }

    /// Letters, digits, hyphens; no hyphen first or last; 1 to 50 characters.
    public static func isValidOrganization(_ name: String) -> Bool {
        RESTClient.isValidOrganization(name)
    }

    /// The login is the identity's id, the value that reviewer votes are matched against.
    public func checkAuth() async throws -> AccountInfo {
        let user = try await identity()
        return AccountInfo(login: user.id, displayName: user.providerDisplayName)
    }

    /// The projects that have a repository, sorted without regard to case.
    public func discoverOwners() async throws -> [String] {
        Self.owners(of: try await readRepositories().known)
    }

    public func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        var diagnostics = Diagnostics()
        let startCount = await client.requestCount

        let viewer = try await identity().id
        let catalog = try await readRepositories()
        diagnostics.skippedPullRequests += catalog.skipped
        let plan = plan(for: scope, catalog: catalog)
        diagnostics.owners = plan.owners
        diagnostics.partialErrors += plan.partialErrors
        diagnostics.repositoriesRead = plan.keep.count

        let reads = try await concurrently(plan.projects, limit: limits.maxConcurrentRequests) {
            try await pullRequests(of: $0)
        }
        // Every project failed: that is a failed refresh, not an empty list.
        if !reads.isEmpty, reads.allSatisfy({ $0.failure != nil }), let failure = reads.first?.failure {
            throw failure
        }
        let found = candidates(in: reads, plan: plan, catalog: catalog, diagnostics: &diagnostics)

        var (snapshots, agents) = try await snapshots(of: found, viewer: viewer, diagnostics: &diagnostics)
        try await addComments(of: agents, to: &snapshots, diagnostics: &diagnostics)
        let updates = PullRequestClassifier.classify(snapshots, rules: rules)

        diagnostics.updatePullRequests = updates.count
        diagnostics.agentPullRequests = updates.count { $0.origin == .agent }
        diagnostics.agentStatusComments = updates.count { $0.agent?.result != nil }
        diagnostics.requestCount = await client.requestCount - startCount
        await lastRefresh.store(diagnostics)
        return updates
    }

    /// What the last refresh found out, for the Diagnostics panel. Contains no token and no pull request
    /// description. Azure DevOps has no security alerts to read here and does not say what a token may do, so
    /// `securityAlertsReadable` and `tokenCanWrite` stay `nil`.
    public func refreshDiagnostics() async -> RefreshDiagnostics? {
        await lastRefresh.diagnostics
    }

    /// The latest budget the service reported; `nil` until a rate limit header arrived.
    public func rateLimitStatus() async -> RateLimitStatus? {
        await client.rateLimit()
    }

    public typealias Diagnostics = RefreshDiagnostics

    private actor LastRefresh {
        var diagnostics: Diagnostics?

        func store(_ diagnostics: Diagnostics) {
            self.diagnostics = diagnostics
        }
    }
}
