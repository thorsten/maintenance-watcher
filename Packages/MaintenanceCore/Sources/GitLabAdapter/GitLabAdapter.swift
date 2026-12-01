import Foundation
import MaintenanceCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The GitLab adapter. All knowledge about GitLab lives in this target.
///
/// It reads with GraphQL queries only and has no write path. A refresh reads the account, the projects it is
/// a member of, the open merge requests of those projects a few projects at a time, and the notes of
/// agent-prepared merge requests (`docs/GITLAB-QUERIES.md`). GitLab reports no request budget in GraphQL,
/// so the adapter does not conform to `RateLimitReporting`.
public struct GitLabAdapter: PlatformAdapter, OwnerDiscovering, DiagnosticsReporting {
    public let platform: Platform = .gitLab
    public let host: String
    public let rules: ClassificationRules
    let limits: Limits
    let client: GraphQLClient
    private let lastRefresh = LastRefresh()

    /// How much the adapter asks for at once. The defaults keep every document below GitLab's complexity
    /// limit of 200; they were measured on gitlab.com (`docs/GITLAB-QUERIES.md`, "Complexity").
    public struct Limits: Hashable, Sendable {
        /// Projects per page of the member list.
        public var projectPageSize: Int
        /// Projects whose merge requests share one request.
        public var projectsPerRequest: Int
        /// Open merge requests per page and project.
        public var mergeRequestPageSize: Int
        /// Requests that may be in flight at the same time, whatever part of a refresh sends them.
        public var maxConcurrentRequests: Int

        public init(
            projectPageSize: Int = 100,
            projectsPerRequest: Int = 2,
            mergeRequestPageSize: Int = 50,
            maxConcurrentRequests: Int = 6
        ) {
            self.projectPageSize = min(max(projectPageSize, 1), 100)
            self.projectsPerRequest = max(projectsPerRequest, 1)
            self.mergeRequestPageSize = min(max(mergeRequestPageSize, 1), 100)
            self.maxConcurrentRequests = max(maxConcurrentRequests, 1)
        }
    }

    /// - Parameters:
    ///   - host: The host of the GitLab instance, such as `gitlab.com`. HTTPS on the default port only.
    ///   - tokenProvider: Called for every request. A thrown error or an empty token is reported as `.auth`.
    ///   - rules: The configurable part of the classification rules.
    ///   - session: The session to send requests with. Tests pass one with a stubbed `URLProtocol`.
    public init(
        host: String,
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
    }

    public func checkAuth() async throws -> AccountInfo {
        let user = try await currentUser().user
        return AccountInfo(login: user.username, displayName: user.name)
    }

    /// The owners of the account's member projects: its own user name first when it has projects, then the
    /// top-level groups sorted without regard to case.
    public func discoverOwners() async throws -> [String] {
        let user = try await currentUser().user
        let projects = try await memberProjects().projects
        return Self.owners(of: projects.map(\.fullPath), user: user.username)
    }

    public func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        var diagnostics = Diagnostics()
        let startCount = await client.requestCount

        let account = try await currentUser()
        let members = try await memberProjects()
        diagnostics.partialErrors += account.partialErrors + members.partialErrors
        let plan = plan(for: scope, members: members.projects, user: account.user.username)
        diagnostics.owners = plan.owners

        let read = try await mergeRequests(of: plan.paths)
        diagnostics.repositoriesRead = read.projects.count { $0.project != nil }
        diagnostics.partialErrors += read.partialErrors
        if read.reduced {
            diagnostics.partialErrors.append("GitLab refused a query as too complex; smaller requests were used.")
        }
        let found = candidates(
            in: read.projects, scope: scope, plan: plan, viewer: account.user.username,
            diagnostics: &diagnostics)

        // The notes of agent-prepared merge requests from the project itself; the agent's status is among them.
        let notes = await agentNotes(of: found.agentBatches)
        diagnostics.agentCommentsReadable = notes.readable
        diagnostics.partialErrors += notes.partialErrors
        var snapshots = found.snapshots
        for index in snapshots.indices {
            let snapshot = snapshots[index]
            snapshots[index].comments = notes.comments[Self.key(snapshot.repository.fullName, snapshot.number)] ?? []
        }
        let updates = PullRequestClassifier.classify(snapshots, rules: rules)

        diagnostics.updatePullRequests = updates.count
        diagnostics.agentPullRequests = updates.count { $0.origin == .agent }
        diagnostics.agentStatusComments = updates.count { $0.agent?.result != nil }
        diagnostics.requestCount = await client.requestCount - startCount
        await lastRefresh.store(diagnostics)
        return updates
    }

    /// What the last refresh found out, for the Diagnostics panel. Contains no token and no merge request
    /// description. GitLab has no security alerts to read and does not say what a token may do, so
    /// `securityAlertsReadable` and `tokenCanWrite` stay `nil`.
    public func refreshDiagnostics() async -> RefreshDiagnostics? {
        await lastRefresh.diagnostics
    }

    public typealias Diagnostics = RefreshDiagnostics

    // MARK: Owners and projects

    /// What a refresh reads: the owners that are switched on, and the projects whose merge requests it asks
    /// for, member projects first, then the extra repositories that are no member project.
    struct Plan: Sendable {
        var owners: [String] = []
        var paths: [String] = []
        /// The extra repositories among `paths`, lowercased. One that cannot be read is named in Diagnostics.
        var extras: Set<String> = []
    }

    func plan(for scope: Scope, members: [ProjectNode], user: String) -> Plan {
        var plan = Plan()
        let excluded = Set(scope.excludedOwners.map { $0.lowercased() })
        let owners =
            scope.owners.isEmpty
            ? Self.owners(of: members.map(\.fullPath), user: user)
            : scope.owners.filter { Mapping.isValidPath($0) && !$0.contains("/") }
        plan.owners = owners.filter { !excluded.contains($0.lowercased()) }
        let selected = Set(plan.owners.map { $0.lowercased() })

        var known: Set<String> = []
        for project in members where Mapping.isValidPath(project.fullPath) {
            guard let owner = Self.owner(of: project.fullPath), selected.contains(owner.lowercased()),
                known.insert(project.fullPath.lowercased()).inserted
            else { continue }
            guard scope.includeForks || !project.isFork, scope.includeArchived || project.archived != true else {
                continue
            }
            plan.paths.append(project.fullPath)
        }
        for repository in scope.extraRepositories where repository.host.lowercased() == host.lowercased() {
            let path = repository.fullName
            guard Mapping.isValidPath(path), known.insert(path.lowercased()).inserted else { continue }
            plan.paths.append(path)
            plan.extras.insert(path.lowercased())
        }
        return plan
    }

    /// The owner of a project: the first part of its full path, a top-level group or a user name.
    static func owner(of path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 2, let first = parts.first, !first.isEmpty else { return nil }
        return String(first)
    }

    /// The owners of these projects, each once: `user` first when it has projects, the rest sorted without
    /// regard to case.
    static func owners(of paths: [String], user: String) -> [String] {
        var seen: Set<String> = []
        var owners: [String] = []
        for path in paths where Mapping.isValidPath(path) {
            if let owner = owner(of: path), seen.insert(owner.lowercased()).inserted {
                owners.append(owner)
            }
        }
        let own = owners.filter { $0.lowercased() == user.lowercased() }
        let groups = owners.filter { $0.lowercased() != user.lowercased() }
            .sorted { $0.lowercased() < $1.lowercased() }
        return own + groups
    }

    // MARK: Merge requests

    struct Candidates: Sendable {
        var snapshots: [PullRequestSnapshot] = []
        /// The agent-prepared merge requests whose notes are read, a notes request each.
        var agentBatches: [NotesBatch] = []
    }

    /// The dependency updates among the merge requests read, as snapshots. The others are dropped here,
    /// before any note is read.
    func candidates(
        in projects: [ProjectRead], scope: Scope, plan: Plan, viewer: String, diagnostics: inout Diagnostics
    ) -> Candidates {
        var found = Candidates()
        var agentIIDs: [String: [String]] = [:]
        var agentPaths: [String] = []
        var seen: Set<String> = []
        for read in projects {
            guard let project = read.project else {
                if plan.extras.contains(read.path.lowercased()) {
                    diagnostics.partialErrors.append("\(read.path) could not be read.")
                }
                continue
            }
            let dropped = !scope.includeForks && project.isFork || !scope.includeArchived && project.archived == true
            for entry in read.nodes {
                guard let node = entry?.value else {
                    diagnostics.skippedPullRequests += 1
                    continue
                }
                guard seen.insert(Self.key(project.fullPath, node.iid)).inserted else { continue }
                diagnostics.fetchedPullRequests += 1
                let origin = OriginClassifier.origin(
                    author: node.author?.username ?? "", headBranch: node.sourceBranch,
                    labels: (node.labels?.nodes ?? []).compactMap { $0?.title }, title: node.title, rules: rules)
                guard !dropped, let origin else { continue }
                guard let snapshot = Mapping.snapshot(from: node, project: project, host: host, viewer: viewer) else {
                    diagnostics.skippedPullRequests += 1
                    continue
                }
                found.snapshots.append(snapshot)
                // A status note can fold merge requests away and raise a warning. Anyone can open a merge
                // request from a fork under an agent's branch name, so only a branch in the project itself
                // gets its notes read. Without the source project it counts as a fork.
                if origin == .agent, let source = node.sourceProjectId, source == node.targetProjectId,
                    Mapping.isValidPath(project.fullPath)
                {
                    if agentIIDs[project.fullPath] == nil { agentPaths.append(project.fullPath) }
                    agentIIDs[project.fullPath, default: []].append(String(snapshot.number))
                }
            }
        }
        found.agentBatches = agentPaths.flatMap { path in
            Self.chunks(agentIIDs[path] ?? [], of: Queries.notesBatchSize).map { NotesBatch(path: path, iids: $0) }
        }
        return found
    }

    /// Identifies a merge request across answers: the project path without regard to case, and the iid.
    static func key(_ path: String, _ iid: some CustomStringConvertible) -> String {
        "\(path.lowercased())!\(iid)"
    }

    static func chunks<Element>(_ elements: [Element], of size: Int) -> [[Element]] {
        stride(from: 0, to: elements.count, by: size).map { Array(elements[$0..<min($0 + size, elements.count)]) }
    }

    /// GitLab pages by cursor; the bound also ends a loop on an answer that never stops.
    static let maxPages = 100

    private actor LastRefresh {
        var diagnostics: Diagnostics?

        func store(_ diagnostics: Diagnostics) {
            self.diagnostics = diagnostics
        }
    }
}
