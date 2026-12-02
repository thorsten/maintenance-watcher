import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

@Suite("Azure DevOps adapter: failures and odd data")
struct FailureTests {
    private typealias Fake = FakeAzureDevOps
    private typealias Repo = FakeAzureDevOps.Repository
    private typealias Pull = FakeAzureDevOps.PullRequest

    private func answer(_ status: Int) -> Stub.Answer { .http(status: status, body: Data("{}".utf8)) }

    private func instance() -> Fake {
        Fake([
            Repo("app", in: "Web", pullRequests: [Pull(id: 1)]),
            Repo("shop", in: "Shop", pullRequests: [Pull(id: 2)]),
        ])
    }

    // MARK: Partial failures

    @Test("a project list that answers 403 or 404 is a partial error; the others are listed", arguments: [403, 404])
    func projectListFails(_ status: Int) async throws {
        let fake = instance()
        fake.intercept = { [self] in $0.kind == "list:Web" ? answer(status) : nil }
        let adapter = makeAdapter(fake.stub())

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number) == [2])
        let errors = try #require(await adapter.refreshDiagnostics()).partialErrors
        #expect(errors.count == 1)
        #expect(errors.first?.contains("Web") == true)
    }

    @Test("a pull request that disappears before its detail is read is left out without an error")
    func detailMissing() async throws {
        let fake = instance()
        fake.intercept = { [self] in $0.kind == "detail:1" ? answer(404) : nil }
        let adapter = makeAdapter(fake.stub())

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number) == [2])
        #expect(try #require(await adapter.refreshDiagnostics()).partialErrors.isEmpty)
    }

    @Test("evaluations that fail leave CI none, review from the votes, and one partial error", arguments: [403, 500])
    func evaluationsFail(_ status: Int) async throws {
        var pull = Pull(id: 1)
        pull.reviewers = [["id": TestIDs.viewerID, "vote": 10]]
        pull.evaluations = [Fake.evaluation("rejected", type: TestIDs.buildType)]
        let fake = Fake([Repo("app", in: "Web", pullRequests: [pull])])
        fake.intercept = { [self] in $0.kind == "evaluations:1" ? answer(status) : nil }
        let adapter = makeAdapter(fake.stub())

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.first?.ci == CIStatus.none)
        #expect(updates.first?.review == .approved)
        #expect(try #require(await adapter.refreshDiagnostics()).partialErrors.count == 1)
    }

    @Test("threads that fail leave the agent pull request listed without comments, with one partial error")
    func threadsFail() async throws {
        let fake = Fake([Repo("app", in: "Web", pullRequests: [Fake.agent(5)])])
        fake.intercept = { [self] in $0.kind == "threads:5" ? answer(500) : nil }
        let adapter = makeAdapter(fake.stub())

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number) == [5])
        #expect(updates.first?.agent?.result == nil)
        let diagnostics = try #require(await adapter.refreshDiagnostics())
        #expect(diagnostics.partialErrors.count == 1)
        #expect(diagnostics.agentCommentsReadable == false)
    }

    // MARK: Failures of the refresh

    @Test("an identity request that answers 401 fails the refresh with .auth")
    func identityRefused() async {
        let fake = instance()
        fake.intercept = { [self] in $0.kind == "identity" ? answer(401) : nil }
        let adapter = makeAdapter(fake.stub())

        let error = await adapterError { try await adapter.listUpdatePullRequests(in: .default) }

        #expect(error == .auth)
    }

    @Test("a repositories request that answers 429 fails the refresh with .rateLimited")
    func repositoriesLimited() async {
        let fake = instance()
        fake.intercept = { [self] in $0.kind == "repositories" ? answer(429) : nil }
        let adapter = makeAdapter(fake.stub())

        let error = await adapterError { try await adapter.listUpdatePullRequests(in: .default) }

        guard case .rateLimited = error else {
            Issue.record("Expected .rateLimited, got \(String(describing: error))")
            return
        }
    }

    @Test("an invalid organisation fails with .unexpected and sends nothing")
    func invalidOrganization() async {
        let stub = instance().stub()
        let adapter = makeAdapter(stub, organization: "bad/org")

        let error = await adapterError { try await adapter.listUpdatePullRequests(in: .default) }

        guard case .unexpected = error else {
            Issue.record("Expected .unexpected, got \(String(describing: error))")
            return
        }
        #expect(stub.requests.isEmpty)
        #expect(!AzureDevOpsAdapter.isValidOrganization("bad/org"))
        #expect(AzureDevOpsAdapter.isValidOrganization("contoso"))
    }

    @Test("an organisation without repositories gives an empty list")
    func noRepositories() async throws {
        let updates = try await makeAdapter(Fake([]).stub()).listUpdatePullRequests(in: .default)

        #expect(updates.isEmpty)
    }

    // MARK: Odd data

    @Test("null creator, reviewers and merge status, and a creator without an id, do not drop the pull request")
    func nullFields() async throws {
        var noCreator = Pull(id: 1)
        noCreator.author = nil
        noCreator.reviewers = nil
        noCreator.mergeStatus = nil
        var noID = Pull(id: 2)
        noID.authorID = nil
        let stub = Fake([Repo("app", in: "Web", pullRequests: [noCreator, noID])]).stub()

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number) == [1, 2])
        #expect(updates.first?.author == "")
        #expect(updates.first?.mergeable == .unknown)
        #expect(updates.first?.review == ReviewState.none)
        #expect(updates.last?.author == "Renovate Bot")
    }

    @Test("a repository without webUrl is built; one without project or with a foreign address is skipped")
    func repositoryAddresses() async throws {
        let plain = Repo("plain", in: "Web", webUrl: nil, pullRequests: [Pull(id: 1)])
        var noProject = Repo("orphan", in: "Web", pullRequests: [Pull(id: 2)])
        noProject.hasProject = false
        let foreign = Repo("foreign", in: "Web", webUrl: "https://dev.azure.com:8443/contoso/Web/_git/foreign")
        let fake = Fake([plain, noProject, foreign])
        fake.malformedRepositories = 1
        let adapter = makeAdapter(fake.stub())

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number) == [1])
        #expect(updates.first?.repository.webURL.absoluteString == "https://dev.azure.com/contoso/Web/_git/plain")
        #expect(try #require(await adapter.refreshDiagnostics()).skippedPullRequests == 3)
    }
}
