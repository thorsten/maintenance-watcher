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

    @Test("evaluations that fail leave CI none, review from the votes, and one partial error", arguments: [403, 404])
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

    @Test(
        "threads that answer 403 or 404 leave the agent pull request listed without comments, with one partial error",
        arguments: [403, 404])
    func threadsFail(_ status: Int) async throws {
        let fake = Fake([Repo("app", in: "Web", pullRequests: [Fake.agent(5)])])
        fake.intercept = { [self] in $0.kind == "threads:5" ? answer(status) : nil }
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

    // MARK: Rejected token, failed refresh, failed detail

    private static let rejections: [Stub.Answer] = [
        .http(status: 401, body: Data()), .http(status: 203, body: Data("<html>sign in</html>".utf8)),
        .redirect(status: 302, location: "https://dev.azure.com/signin"),
    ]

    @Test("a rejected token after the identity ends the refresh with .auth, whichever request it hits")
    func rejectedInTheMiddle() async {
        for kind in ["list:Web", "detail:5", "evaluations:5", "threads:5"] {
            for rejection in Self.rejections {
                let fake = Fake([Repo("app", in: "Web", pullRequests: [Fake.agent(5)])])
                fake.intercept = { $0.kind == kind ? rejection : nil }
                let adapter = makeAdapter(fake.stub())

                let error = await adapterError { try await adapter.listUpdatePullRequests(in: .default) }

                #expect(error == .auth, "\(kind)")
            }
        }
    }

    @Test("a 403 on detail, evaluations or threads is tolerated")
    func forbiddenIsTolerated() async throws {
        for kind in ["detail:5", "evaluations:5", "threads:5"] {
            let fake = Fake([Repo("app", in: "Web", pullRequests: [Fake.agent(5)])])
            fake.intercept = { [self] in $0.kind == kind ? answer(403) : nil }

            let updates = try await makeAdapter(fake.stub()).listUpdatePullRequests(in: .default)

            #expect(updates.map(\.number) == [5], "\(kind)")
        }
    }

    @Test("when every project fails the refresh fails; with one left it lists that one")
    func everyProjectFails() async throws {
        let fake = instance()
        fake.intercept = { [self] in $0.kind.hasPrefix("list:") ? answer(500) : nil }
        let adapter = makeAdapter(fake.stub())

        let error = await adapterError { try await adapter.listUpdatePullRequests(in: .default) }

        guard case .unexpected = error else {
            Issue.record("Expected .unexpected, got \(String(describing: error))")
            return
        }
        let forbidden = instance()
        forbidden.intercept = { [self] in $0.kind.hasPrefix("list:") ? answer(403) : nil }
        let forbiddenError = await adapterError {
            try await makeAdapter(forbidden.stub()).listUpdatePullRequests(in: .default)
        }
        #expect(forbiddenError == .auth)
    }

    @Test("a detail that fails with 403 keeps the pull request from the list, without threads")
    func detailForbidden() async throws {
        let fake = Fake([Repo("app", in: "Web", pullRequests: [Fake.agent(5), Pull(id: 6)])])
        fake.intercept = { [self] in $0.kind.hasPrefix("detail:") ? answer(403) : nil }
        let stub = fake.stub()
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number) == [5, 6])
        #expect(try #require(await adapter.refreshDiagnostics()).partialErrors.count == 2)
        #expect(stub.kinds.filter { $0.hasPrefix("threads:") }.isEmpty)
    }

    // MARK: Transient failures end the refresh

    private func endsWithUnexpected(_ fake: Fake, _ kind: String, _ answer: Stub.Answer) async {
        fake.intercept = { $0.kind == kind ? answer : nil }
        let error = await adapterError { try await makeAdapter(fake.stub()).listUpdatePullRequests(in: .default) }
        guard case .unexpected = error else {
            Issue.record("Expected .unexpected for \(kind), got \(String(describing: error))")
            return
        }
    }

    @Test("500 on one of two project lists ends the refresh")
    func projectListTransient() async {
        await endsWithUnexpected(instance(), "list:Web", answer(500))
    }

    @Test("an undecodable project list ends the refresh")
    func projectListUndecodable() async {
        await endsWithUnexpected(instance(), "list:Web", .http(status: 200, body: Data("not json".utf8)))
    }

    @Test(
        "500 on a detail, evaluations or threads request ends the refresh",
        arguments: ["detail:5", "evaluations:5", "threads:5"])
    func requestTransient(_ kind: String) async {
        await endsWithUnexpected(Fake([Repo("app", in: "Web", pullRequests: [Fake.agent(5)])]), kind, answer(500))
    }
}
