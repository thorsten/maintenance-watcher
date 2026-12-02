import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

@Suite("Azure DevOps adapter: refresh")
struct AdapterTests {
    private typealias Fake = FakeAzureDevOps
    private typealias Repo = FakeAzureDevOps.Repository
    private typealias Pull = FakeAzureDevOps.PullRequest

    private func listed(_ updates: [UpdatePullRequest]) -> [String] {
        updates.map { "\($0.repository.fullName)!\($0.number)" }
    }

    private func numbers(_ updates: [UpdatePullRequest]) -> [Int] { updates.map(\.number) }

    // MARK: Account and owners

    @Test("checkAuth returns the identity id as the login and the display name")
    func checkAuth() async throws {
        let stub = Fake([]).stub()

        let info = try await makeAdapter(stub).checkAuth()

        #expect(info == AccountInfo(login: TestIDs.viewerID, displayName: "Ada Fabrikam"))
        #expect(stub.kinds == ["identity"])
    }

    @Test("the owners are the projects that have a repository, sorted without regard to case")
    func discoverOwners() async throws {
        let stub = Fake([
            Repo("a", in: "web"), Repo("b", in: "web"), Repo("c", in: "Fabrikam Shop"), Repo("d", in: "alpha"),
        ]).stub()

        let owners = try await makeAdapter(stub).discoverOwners()

        #expect(owners == ["alpha", "Fabrikam Shop", "web"])
        #expect(stub.kinds == ["repositories"])
    }

    // MARK: Order and count

    @Test("identity, repositories, one list per project, two requests per update, none for a feature")
    func requestOrder() async throws {
        let stub = Fake([
            Repo("app", in: "Web", pullRequests: [Pull(id: 1), Fake.feature(2)]),
            Repo("web shop", in: "Fabrikam Shop", pullRequests: [Pull(id: 3)]),
        ]).stub()
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(listed(updates) == ["contoso/Fabrikam Shop/web shop!3", "contoso/Web/app!1"])
        #expect(
            stub.kinds == [
                "identity", "repositories", "list:Fabrikam Shop", "list:Web", "detail:3", "evaluations:3",
                "detail:1", "evaluations:1",
            ])
        #expect(updates.allSatisfy { $0.origin == .renovate && $0.repository.host == "dev.azure.com" })
        #expect(try #require(await adapter.refreshDiagnostics()).requestCount == 8)
    }

    // MARK: Scope

    private func scopeInstance() -> Fake {
        Fake([
            Repo("app", in: "Web", pullRequests: [Pull(id: 1)]),
            Repo("tool", in: "Other", pullRequests: [Pull(id: 2)]),
            Repo("lib", in: "Other", pullRequests: [Pull(id: 3)]),
            Repo("x", in: "Third", pullRequests: [Pull(id: 4)]),
        ])
    }

    @Test("an excluded project is not asked; given owners are the only ones read")
    func excludedAndGivenOwners() async throws {
        let excluding = scopeInstance().stub()
        let only = scopeInstance().stub()

        let without = try await makeAdapter(excluding).listUpdatePullRequests(in: Scope(excludedOwners: ["other"]))
        let third = try await makeAdapter(only).listUpdatePullRequests(in: Scope(owners: ["Third"]))

        #expect(numbers(without) == [4, 1])
        #expect(!excluding.kinds.contains("list:Other"))
        #expect(numbers(third) == [4])
        #expect(only.kinds.filter { $0.hasPrefix("list:") } == ["list:Third"])
    }

    @Test("an extra repository makes its project asked even when excluded, and only it is kept")
    func extraRepository() async throws {
        let stub = scopeInstance().stub()
        let scope = Scope(excludedOwners: ["Other"], extraRepositories: [extra("contoso/Other", "tool")])

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: scope)

        #expect(numbers(updates) == [4, 1, 2])
        #expect(stub.kinds.contains("list:Other"))
    }

    @Test("an extra repository under another organisation or host is ignored")
    func foreignExtraRepository() async throws {
        let stub = scopeInstance().stub()
        let scope = Scope(
            excludedOwners: ["Other"],
            extraRepositories: [
                extra("fabrikam/Other", "tool"), extra("contoso/Other", "tool", host: "gitlab.com"),
                extra("contoso", "tool"),
            ])

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: scope)

        #expect(numbers(updates) == [4, 1])
        #expect(!stub.kinds.contains("list:Other"))
    }

    @Test("an extra repository that does not exist is named in Diagnostics, and the refresh goes on")
    func missingExtraRepository() async throws {
        let stub = scopeInstance().stub()
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(
            in: Scope(owners: ["Web"], extraRepositories: [extra("contoso/Web", "gone")]))

        #expect(numbers(updates) == [1])
        #expect(try #require(await adapter.refreshDiagnostics()).partialErrors == ["Web/gone could not be read."])
    }

    @Test("forks and disabled repositories are left out unless the scope includes them")
    func forksAndDisabled() async throws {
        func read(_ scope: Scope) async throws -> [Int] {
            var fork = Repo("fork", in: "Web", pullRequests: [Pull(id: 2)])
            fork.isFork = true
            var old = Repo("old", in: "Web", pullRequests: [Pull(id: 3)])
            old.isDisabled = true
            let stub = Fake([Repo("app", in: "Web", pullRequests: [Pull(id: 1)]), fork, old]).stub()
            return numbers(try await makeAdapter(stub).listUpdatePullRequests(in: scope))
        }

        #expect(try await read(.default) == [1])
        #expect(try await read(Scope(includeForks: true)) == [1, 2])
        #expect(try await read(Scope(includeArchived: true)) == [1, 3])
        #expect(try await read(Scope(includeForks: true, includeArchived: true)) == [1, 2, 3])
    }

    // MARK: Paging

    private let pageSize2 = AzureDevOpsAdapter.Limits(
        pullRequestPageSize: 2, maxPagesPerProject: 4, maxConcurrentRequests: 1)

    @Test("a project is read page by page until a page is not full")
    func pages() async throws {
        let stub = Fake([Repo("app", in: "Web", pullRequests: (1...5).map { Pull(id: $0) })]).stub()

        let updates = try await makeAdapter(stub, limits: pageSize2).listUpdatePullRequests(in: .default)

        #expect(numbers(updates) == [1, 2, 3, 4, 5])
        let lists = stub.requests.filter { $0.kind.hasPrefix("list:") }
        #expect(lists.map { $0.query("$skip") } == ["0", "2", "4"])
        #expect(lists.allSatisfy { $0.query("$top") == "2" && $0.query("searchCriteria.status") == "active" })
    }

    @Test("a pull request found on two pages is kept once")
    func duplicates() async throws {
        let stub = Fake([Repo("app", in: "Web", pullRequests: [Pull(id: 1), Pull(id: 2), Pull(id: 1), Pull(id: 3)])])
            .stub()
        let adapter = makeAdapter(stub, limits: pageSize2)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(numbers(updates) == [1, 2, 3])
        #expect(try #require(await adapter.refreshDiagnostics()).fetchedPullRequests == 3)
    }

    @Test("a project that repeats the same full page ends after the page that adds nothing")
    func repeatedPage() async throws {
        let repository = Repo("app", in: "Web")
        let fake = Fake([repository])
        fake.intercept = { request in
            guard request.kind.hasPrefix("list:") else { return nil }
            let items = [Fake.feature(1), Fake.feature(2)].map { Fake.json($0, in: repository) }
            return .http(body: (try? JSONSerialization.data(withJSONObject: ["value": items])) ?? Data())
        }
        let stub = fake.stub()

        _ = try await makeAdapter(stub, limits: pageSize2).listUpdatePullRequests(in: .default)

        #expect(stub.kinds.filter { $0.hasPrefix("list:") }.count == 2)
    }

    @Test("a project that always answers a new full page ends after the page bound and is named")
    func endlessPages() async throws {
        let repository = Repo("app", in: "Web")
        let fake = Fake([repository])
        fake.intercept = { request in
            guard request.kind.hasPrefix("list:"), let skip = request.query("$skip").flatMap(Int.init) else {
                return nil
            }
            let items = [Fake.feature(skip + 1), Fake.feature(skip + 2)].map { Fake.json($0, in: repository) }
            return .http(body: (try? JSONSerialization.data(withJSONObject: ["value": items])) ?? Data())
        }
        let stub = fake.stub()
        let adapter = makeAdapter(stub, limits: pageSize2)

        _ = try await adapter.listUpdatePullRequests(in: .default)

        #expect(stub.kinds.filter { $0.hasPrefix("list:") }.count == 4)
        let errors = try #require(await adapter.refreshDiagnostics()).partialErrors
        #expect(errors.count == 1)
        #expect(errors.first?.contains("Web") == true)
    }

    // MARK: Accounts, parsing

    @Test("two organisations with the same project, repository and number give different snapshots")
    func twoAccounts() async throws {
        func read(_ organization: String) async throws -> UpdatePullRequest {
            let url = Fake.webUrl(project: "Web", name: "app", organization: organization)
            let stub = Fake([Repo("app", in: "Web", webUrl: url, pullRequests: [Pull(id: 7)])]).stub()
            let updates = try await makeAdapter(stub, organization: organization).listUpdatePullRequests(in: .default)
            return try #require(updates.first)
        }

        let alpha = try await read("alpha")
        let beta = try await read("beta")

        #expect(alpha.repository.fullName == "alpha/Web/app")
        #expect(beta.repository.fullName == "beta/Web/app")
        #expect(alpha.webURL.absoluteString == "https://dev.azure.com/alpha/Web/_git/app/pullrequest/7")
        #expect(beta.webURL.absoluteString == "https://dev.azure.com/beta/Web/_git/app/pullrequest/7")
        #expect(alpha.id != beta.id)
    }

    @Test("the onboarding pull request is not listed; a long package table is read from the detail")
    func renovate() async throws {
        let rows = (1...30).map { "| `package-\($0)` | `1.0.0` -> `1.1.0` |" }
        var big = Pull(id: 2, title: "Update all dependencies")
        big.description = (["| Package | Change |", "| --- | --- |"] + rows).joined(separator: "\n")
        let stub = Fake([
            Repo(
                "app", in: "Web",
                pullRequests: [Pull(id: 1, title: "Configure Renovate", branch: "renovate/configure"), big])
        ]).stub()

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: .default)

        #expect(numbers(updates) == [2])
        #expect(updates.first?.updates.count == 30)
        #expect(stub.kinds.filter { $0.hasPrefix("detail:") } == ["detail:2"])
    }

    @Test("a list without labels still finds a branch-based update; the detail's labels reach the snapshot")
    func labels() async throws {
        let fake = Fake([Repo("app", in: "Web", pullRequests: [Pull(id: 1, labels: ["security"])])])
        fake.listCarriesLabels = false

        let updates = try await makeAdapter(fake.stub()).listUpdatePullRequests(in: .default)

        #expect(numbers(updates) == [1])
        #expect(updates.first?.isSecurity == true)
    }

    // MARK: Rate limit and diagnostics

    @Test("the rate limit is what the last answer carried, or nothing")
    func rateLimit() async throws {
        let plain = Fake([]).stub()
        let limited = Fake([])
        limited.headers = [
            "X-RateLimit-Limit": "200", "X-RateLimit-Remaining": "15", "X-RateLimit-Reset": "1796054600",
        ]
        let stub = limited.stub()
        let adapter = makeAdapter(stub)
        let none = makeAdapter(plain)

        _ = try await adapter.listUpdatePullRequests(in: .default)
        _ = try await none.listUpdatePullRequests(in: .default)

        #expect(
            await adapter.rateLimitStatus()
                == RateLimitStatus(limit: 200, remaining: 15, resetAt: Date(timeIntervalSince1970: 1_796_054_600)))
        #expect(await none.rateLimitStatus() == nil)
    }

    @Test("Diagnostics counts what the fake holds")
    func diagnostics() async throws {
        var withStatus = Fake.agent(5)
        withStatus.threads = [
            Fake.thread([Fake.comment(by: Fake.agentID, Fake.status("ready"), at: "2026-11-30T10:00:00Z")])
        ]
        let stub = Fake([
            Repo(
                "app", in: "Web",
                pullRequests: [Pull(id: 1), Pull(id: 2), Fake.feature(3), Fake.feature(4), withStatus, Fake.agent(6)]),
            Repo("web shop", in: "Fabrikam Shop", pullRequests: [Pull(id: 8)]),
            Repo("nowhere", in: "Fabrikam Shop", webUrl: "https://evil.example/contoso/x/_git/y"),
        ]).stub()
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        let diagnostics = try #require(await adapter.refreshDiagnostics())
        #expect(updates.count == 5)
        #expect(diagnostics.owners == ["Fabrikam Shop", "Web"])
        #expect(diagnostics.fetchedPullRequests == 7)
        #expect(diagnostics.updatePullRequests == 5)
        #expect(diagnostics.agentPullRequests == 2)
        #expect(diagnostics.agentStatusComments == 1)
        #expect(diagnostics.skippedPullRequests == 1)
        #expect(diagnostics.repositoriesRead == 2)
        #expect(diagnostics.agentCommentsReadable == true)
        #expect(diagnostics.securityAlertsReadable == nil)
        #expect(diagnostics.tokenCanWrite == nil)
        #expect(diagnostics.requestCount == stub.requests.count)
        #expect(diagnostics.partialErrors.isEmpty)
    }
}
