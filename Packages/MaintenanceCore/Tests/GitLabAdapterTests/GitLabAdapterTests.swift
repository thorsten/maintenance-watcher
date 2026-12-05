import Foundation
import MaintenanceCore
import Testing

@testable import GitLabAdapter

@Suite("GitLab adapter: refresh")
struct GitLabAdapterTests {
    private typealias Project = FakeGitLab.Project
    private let update = { (iid: Int, path: String) in FakeGitLab.mergeRequest(iid, in: path) }

    /// Member projects of `alice` in her own namespace and in three groups, with an update each except one.
    private func instance() -> FakeGitLab {
        FakeGitLab([
            Project(path: "alice/dotfiles", mergeRequests: [update(1, "alice/dotfiles")]),
            Project(
                path: "platform/api",
                mergeRequests: [update(2, "platform/api"), FakeGitLab.feature(3, in: "platform/api")]),
            Project(path: "platform/tools/cli"),
            Project(path: "zeta/app", mergeRequests: [update(4, "zeta/app")]),
            Project(path: "other/team/project", mergeRequests: [update(5, "other/team/project")]),
        ])
    }

    private func listed(_ updates: [UpdatePullRequest]) -> [String] {
        updates.map { "\($0.repository.fullName)!\($0.number)" }
    }

    @Test("a default refresh reads every page of projects, then their merge requests a few projects at a time")
    func defaultRefresh() async throws {
        let stub = instance().stub()

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: .default)

        #expect(
            listed(updates) == ["alice/dotfiles!1", "platform/api!2", "zeta/app!4", "other/team/project!5"])
        #expect(updates.allSatisfy { $0.origin == .renovate && $0.repository.host == FakeGitLab.host })
        #expect(stub.requests.first?.query == Queries.currentUser)
        #expect(stub.projectRequests.map { $0.variables["after"] as? String } == [nil, "projects-2", "projects-4"])
        #expect(stub.projectRequests.allSatisfy { $0.variables["first"] as? Int == 2 })
        #expect(
            stub.mergeRequestRequests.map(\.paths) == [
                ["alice/dotfiles", "platform/api"], ["platform/tools/cli", "zeta/app"], ["other/team/project"],
            ])
        #expect(stub.mergeRequestRequests.allSatisfy { $0.variables["first"] as? Int == 2 })
        #expect(stub.mergeRequestRequests.allSatisfy { $0.variables["after0"] is NSNull })
        #expect(stub.requests.count == 7)
    }

    @Test("a project reached without membership of its group counts under its top-level group")
    func projectWithoutGroup() async throws {
        let adapter = makeAdapter(instance().stub())

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        let project = try #require(updates.first { $0.number == 5 })
        #expect(project.repository.owner == "other/team")
        #expect(project.repository.name == "project")
        #expect(await adapter.refreshDiagnostics()?.owners == ["alice", "other", "platform", "zeta"])
    }

    @Test("switched-off owners are left out without regard to case; given owners are the only ones read")
    func ownersOfTheScope() async throws {
        let excluding = instance().stub()
        let only = instance().stub()

        let withoutPlatform = try await makeAdapter(excluding).listUpdatePullRequests(
            in: Scope(excludedOwners: ["Platform"]))
        let zeta = try await makeAdapter(only).listUpdatePullRequests(in: Scope(owners: ["zeta"]))

        #expect(listed(withoutPlatform) == ["alice/dotfiles!1", "zeta/app!4", "other/team/project!5"])
        #expect(!excluding.mergeRequestRequests.flatMap(\.paths).contains { $0.hasPrefix("platform/") })
        #expect(listed(zeta) == ["zeta/app!4"])
        #expect(only.mergeRequestRequests.map(\.paths) == [["zeta/app"]])
    }

    @Test("extra repositories on the host are read; others, invalid ones and member projects add no request")
    func extraRepositories() async throws {
        let gitlab = FakeGitLab([
            Project(path: "alice/dotfiles", mergeRequests: [update(1, "alice/dotfiles")]),
            Project(path: "group/sub/project", member: false, mergeRequests: [update(6, "group/sub/project")]),
        ])
        let stub = gitlab.stub()
        let scope = Scope(extraRepositories: [
            extra("group/sub", "project"), extra("group", "elsewhere", host: "gitlab.com"),
            extra("bad group", "project"), extra("group/../x", "project"), extra("Alice", "dotfiles"),
        ])

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: scope)

        #expect(listed(updates) == ["alice/dotfiles!1", "group/sub/project!6"])
        #expect(stub.mergeRequestRequests.map(\.paths) == [["alice/dotfiles", "group/sub/project"]])
    }

    @Test("an extra repository GitLab does not show is named in Diagnostics, and the refresh goes on")
    func unreadableExtraRepository() async throws {
        let stub = instance().stub()
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(
            in: Scope(owners: ["alice"], extraRepositories: [extra("group/sub", "project")]))

        #expect(listed(updates) == ["alice/dotfiles!1"])
        #expect(await adapter.refreshDiagnostics()?.partialErrors == ["group/sub/project could not be read."])
        // Only the projects GitLab answered for count as read.
        #expect(await adapter.refreshDiagnostics()?.repositoriesRead == 1)
    }

    @Test("archived projects and forks are left out unless the scope includes them")
    func archivedAndForks() async throws {
        func read(_ scope: Scope) async throws -> [String] {
            let stub = FakeGitLab([
                Project(path: "alice/old", archived: true, mergeRequests: [update(1, "alice/old")]),
                Project(path: "alice/fork", fork: true, mergeRequests: [update(2, "alice/fork")]),
                Project(path: "alice/app", mergeRequests: [update(3, "alice/app")]),
            ]).stub()
            return listed(try await makeAdapter(stub).listUpdatePullRequests(in: scope))
        }

        #expect(try await read(.default) == ["alice/app!3"])
        #expect(try await read(Scope(includeForks: true)) == ["alice/fork!2", "alice/app!3"])
        #expect(
            try await read(Scope(includeForks: true, includeArchived: true))
                == ["alice/old!1", "alice/fork!2", "alice/app!3"])
    }

    @Test("an archived extra repository is left out too")
    func archivedExtra() async throws {
        let stub = FakeGitLab([
            Project(path: "group/old", archived: true, member: false, mergeRequests: [update(1, "group/old")])
        ]).stub()

        let updates = try await makeAdapter(stub).listUpdatePullRequests(
            in: Scope(extraRepositories: [extra("group", "old")]))

        #expect(updates.isEmpty)
    }

    @Test("a project with more merge requests gets its next page; one seen twice is kept once")
    func mergeRequestPages() async throws {
        let first = update(1, "alice/app")
        let gitlab = FakeGitLab([
            // GitLab pages by offset: a merge request can move to the next page while it is read.
            Project(path: "alice/app", mergeRequests: [first, update(2, "alice/app"), first, update(3, "alice/app")]),
            Project(path: "alice/web", mergeRequests: [update(4, "alice/web")]),
        ])
        let stub = gitlab.stub()
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(listed(updates) == ["alice/app!1", "alice/app!2", "alice/app!3", "alice/web!4"])
        #expect(stub.mergeRequestRequests.map(\.paths) == [["alice/app", "alice/web"], ["alice/app"]])
        #expect(stub.mergeRequestRequests.last?.variables["after0"] as? String == "mr-2")
        #expect(await adapter.refreshDiagnostics()?.fetchedPullRequests == 4)
    }

    @Test("merge requests that are no dependency update are not listed")
    func onlyUpdates() async throws {
        let updates = try await makeAdapter(instance().stub()).listUpdatePullRequests(in: Scope(owners: ["platform"]))

        #expect(listed(updates) == ["platform/api!2"])
    }

    @Test("Renovate: its updates are listed, its onboarding is not; the title or the label marks security")
    func renovate() async throws {
        let path = "alice/app"
        let gitlab = FakeGitLab([
            Project(
                path: path,
                mergeRequests: [
                    FakeGitLab.mergeRequest(1, in: path),
                    FakeGitLab.mergeRequest(
                        2, in: path, title: "Configure Renovate", branch: "renovate/configure"),
                    FakeGitLab.mergeRequest(
                        3, in: path, title: "Update dependency minimist to v1.2.8 [SECURITY]",
                        branch: "renovate/npm-minimist-vulnerability"),
                    FakeGitLab.mergeRequest(
                        4, in: path, title: "Update dependency express to v5", branch: "renovate/express-5.x",
                        labels: ["dependencies", "security"]),
                ])
        ])

        let updates = try await makeAdapter(gitlab.stub()).listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number) == [1, 3, 4])
        #expect(updates.allSatisfy { $0.origin == .renovate })
        #expect(updates.filter(\.isSecurity).map(\.number) == [3, 4])
        #expect(updates.first?.updates.first?.name == "lodash")
    }

    @Test("the review state is the account's own, with the account of the same refresh")
    func reviewStates() async throws {
        let path = "alice/app"
        func reviewed(by user: String) -> FakeGitLab {
            let gitlab = FakeGitLab([
                Project(
                    path: path,
                    mergeRequests: [
                        FakeGitLab.mergeRequest(1, in: path, approvedBy: [user]),
                        FakeGitLab.mergeRequest(2, in: path, reviewers: [user: "REQUESTED_CHANGES"]),
                        FakeGitLab.mergeRequest(3, in: path, approved: false, reviewers: ["bob-example": "REVIEWED"]),
                        FakeGitLab.mergeRequest(4, in: path),
                    ])
            ])
            return gitlab
        }
        let owner = reviewed(by: "alice")
        let limits = GitLabAdapter.Limits(mergeRequestPageSize: 10, maxConcurrentRequests: 1)

        let updates = try await makeAdapter(owner.stub(), limits: limits).listUpdatePullRequests(in: .default)
        let stranger = reviewed(by: "alice")
        stranger.user = "carol-example"
        let theirs = try await makeAdapter(stranger.stub(), limits: limits).listUpdatePullRequests(
            in: Scope(owners: ["alice"]))

        #expect(updates.map(\.review) == [.approved, .changesRequested, .reviewRequired, ReviewState.none])
        #expect(theirs.map(\.review) == [ReviewState.none, ReviewState.none, .reviewRequired, ReviewState.none])
    }

    @Test("two refreshes of one adapter at the same time each return their own diagnostics")
    func diagnosticsOfConcurrentRefreshes() async throws {
        let adapter = makeAdapter(instance().stub()).adapter

        async let first = adapter.refresh(in: .default)
        async let second = adapter.refresh(in: .default)
        let results = try await [first, second]

        // Each run counts its own seven requests, not the fourteen both sent.
        #expect(results.map { $0.diagnostics?.requestCount } == [7, 7])
        #expect(results[0] == results[1])
    }

    @Test("Diagnostics describe the last refresh, and nothing before the first")
    func diagnostics() async throws {
        let gitlab = instance()
        gitlab.projects[0].mergeRequests.append(["iid": 99, "title": "An entry that does not decode"])
        let adapter = makeAdapter(gitlab.stub())
        #expect(await adapter.refreshDiagnostics() == nil)

        _ = try await adapter.listUpdatePullRequests(in: .default)

        let diagnostics = try #require(await adapter.refreshDiagnostics())
        #expect(diagnostics.owners == ["alice", "other", "platform", "zeta"])
        #expect(diagnostics.requestCount == 7)
        #expect(diagnostics.repositoriesRead == 5)
        #expect(diagnostics.fetchedPullRequests == 5)
        #expect(diagnostics.updatePullRequests == 4)
        #expect(diagnostics.skippedPullRequests == 1)
        #expect(diagnostics.agentPullRequests == 0)
        #expect(diagnostics.agentStatusComments == 0)
        #expect(diagnostics.agentCommentsReadable == nil)
        #expect(diagnostics.partialErrors.isEmpty)
        #expect(diagnostics.securityAlertsReadable == nil)
        #expect(diagnostics.tokenCanWrite == nil)
    }

    @Test("an account without projects gets an empty list and no merge request request")
    func noProjects() async throws {
        let stub = FakeGitLab([]).stub()

        let adapter = makeAdapter(stub)
        #expect(try await adapter.listUpdatePullRequests(in: .default).isEmpty)
        #expect(stub.mergeRequestRequests.isEmpty)
        #expect(await adapter.refreshDiagnostics()?.repositoriesRead == 0)
    }

    @Test("the default limits are the measured ones")
    func defaultLimits() {
        let limits = GitLabAdapter.Limits()

        #expect(limits.projectPageSize == 100)
        #expect(limits.projectsPerRequest == Queries.projectsPerDocument)
        #expect(limits.projectsPerRequest == 2)
        #expect(limits.mergeRequestPageSize == Queries.mergeRequestsPerPage)
        #expect(limits.mergeRequestPageSize == 50)
        #expect(limits.maxConcurrentRequests == 6)
        #expect(GitLabAdapter.Limits(projectPageSize: 500, mergeRequestPageSize: 0).projectPageSize == 100)
        #expect(GitLabAdapter.Limits(projectsPerRequest: 0, mergeRequestPageSize: 0).mergeRequestPageSize == 1)
    }
}
