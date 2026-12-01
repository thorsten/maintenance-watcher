import Foundation
import MaintenanceCore
import Testing

@Suite("Mock adapter")
struct MockAdapterTests {
    private let adapter = MockAdapter(now: Fixtures.now)

    private func fetch() async throws -> [UpdatePullRequest] {
        try await adapter.listUpdatePullRequests(in: .default)
    }

    @Test("covers every origin, update type, CI status, review state and mergeable state")
    func coversEveryState() async throws {
        let list = try await fetch()

        #expect(Set(list.map(\.origin)) == Set(Origin.allCases))
        #expect(Set(list.map(\.updateType)) == Set(UpdateType.allCases))
        #expect(Set(list.map(\.ci)) == Set(CIStatus.allCases))
        #expect(Set(list.map(\.review)) == Set(ReviewState.allCases))
        #expect(Set(list.map(\.mergeable)).isSuperset(of: [.clean, .conflicting]))
    }

    @Test("contains a draft, a security update, grouped updates, an agent pull request and an unparsed one")
    func coversSpecialCases() async throws {
        let list = try await fetch()

        #expect(list.contains { $0.isDraft })
        #expect(list.contains { $0.isSecurity })
        #expect(list.contains { $0.updates.count > 1 })
        #expect(list.contains { $0.origin == .agent && $0.agent != nil })
        #expect(list.contains { $0.updates.isEmpty && $0.updateType == .unknown })
    }

    @Test("is fixed: identities are unique and stable, and several repositories are present")
    func isFixed() async throws {
        let first = try await fetch()
        let second = try await fetch()

        #expect(first == second)
        #expect(Set(first.map(\.id)).count == first.count)
        #expect(Set(first.map(\.repository)).count >= 3)
        #expect(first.allSatisfy { $0.createdAt <= Fixtures.now })
    }

    @Test("its counter matches the documented value")
    func counter() async throws {
        #expect(ReviewCounter.count(try await fetch()) == MockData.needsReviewCount)
    }

    @Test("the second account shares a repository name with the first, on another host")
    func secondAccount() {
        let first = MockData.pullRequests(now: Fixtures.now)
        let second = MockData.secondAccount(now: Fixtures.now)

        #expect(second.count == 2)
        #expect(Set(second.map(\.repository.fullName)) == ["acme/storefront"])
        #expect(Set(second.map(\.repository.host)) == ["ghe.example.com"])
        #expect(first.contains { $0.repository.fullName == "acme/storefront" && $0.repository.host == "github.com" })
        #expect(Set(second.map(\.id)).isDisjoint(with: Set(first.map(\.id))))
        #expect(MockData.pullRequests(now: Fixtures.now).count == first.count)
    }

    @Test("the agent states cover every result, and only the ready one folds what it replaces")
    func agentStates() throws {
        let list = MockData.agentStates(now: Fixtures.now)
        let overview = PullRequestOverview(pullRequests: list)

        #expect(Set(list.compactMap { $0.agent?.result }) == Set(AgentInfo.Result.allCases))
        #expect(Set(list.map(\.id)).count == list.count)
        let ready = try #require(list.first { $0.agent?.result == .ready })
        #expect(overview.superseded[ready.id]?.map(\.number) == [505, 498])
        #expect(overview.superseded.count == 1)
        // The ready one inherits the security mark of what it replaces; 507 stays a row.
        #expect(overview.pullRequests.first { $0.id == ready.id }?.isSecurity == true)
        #expect(overview.pullRequests.map(\.number).sorted() == [507, 510, 511, 512])
    }

    @Test("only links to https URLs on its host")
    func httpsOnly() async throws {
        for pullRequest in try await fetch() {
            #expect(pullRequest.webURL.scheme == "https")
            #expect(pullRequest.webURL.host == pullRequest.repository.host)
        }
    }

    @Test("survives a JSON round trip")
    func codableRoundTrip() async throws {
        let list = try await fetch()
        let data = try JSONEncoder().encode(list)

        #expect(try JSONDecoder().decode([UpdatePullRequest].self, from: data) == list)
    }

    @Test("reports its account")
    func checkAuth() async throws {
        #expect(try await adapter.checkAuth().login == "octocat")
    }

    @Test("the empty variant returns no pull requests")
    func emptyVariant() async throws {
        #expect(try await MockAdapter.empty.listUpdatePullRequests(in: .default).isEmpty)
    }

    @Test("the failing variant throws its error from every call")
    func failingVariant() async {
        let failing = MockAdapter.failing(.auth)

        await #expect(throws: AdapterError.auth) { try await failing.checkAuth() }
        await #expect(throws: AdapterError.auth) { try await failing.listUpdatePullRequests(in: .default) }
    }

    @Test("the GitLab account has merge requests on its own host, one in a nested group")
    func gitLabAccount() {
        let list = MockData.gitLabAccount(now: Fixtures.now)

        #expect(!list.isEmpty)
        #expect(Set(list.map(\.id.platform)) == [.gitLab])
        #expect(
            list.allSatisfy { $0.id.host == "gitlab.example.com" && $0.id.description.contains("gitlab.example.com") })
        #expect(
            list.allSatisfy {
                $0.webURL.host == "gitlab.example.com" && $0.repository.webURL.host == "gitlab.example.com"
            })
        #expect(list.contains { $0.repository.owner.contains("/") && $0.repository.fullName == "platform/tools/cli" })
        #expect(Set(list.map(\.id)).count == list.count)
    }
}
