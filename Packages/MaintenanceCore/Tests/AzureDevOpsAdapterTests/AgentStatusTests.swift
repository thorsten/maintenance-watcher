import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

/// Level 2 of the agent convention: the status comment of agent-prepared pull requests.
@Suite("Azure DevOps adapter: agent status")
struct AgentStatusTests {
    private typealias Fake = FakeAzureDevOps
    private typealias Repo = FakeAzureDevOps.Repository
    private typealias Pull = FakeAzureDevOps.PullRequest

    private static let supersedes = """
        <!-- maintenance-agent:status v1 -->
        ```json
        {"schema": 1, "result": "ready", "supersedes": [3, 4]}
        ```
        """

    private func read(_ pull: Pull, in repository: Repo? = nil) async throws -> (Stub, [UpdatePullRequest]) {
        let fake = Fake([repository ?? Repo("app", in: "Web", pullRequests: [pull])])
        let stub = fake.stub()
        return (stub, try await makeAdapter(stub).listUpdatePullRequests(in: .default))
    }

    @Test("a status comment by the creator's id is read and folds its supersedes")
    func creatorComment() async throws {
        var pull = Fake.agent(5)
        pull.threads = [Fake.thread([Fake.comment(by: Fake.agentID, Self.supersedes)])]

        let (stub, updates) = try await read(pull)

        let agent = try #require(updates.first?.agent)
        #expect(agent.result == .ready)
        #expect(agent.supersedes == [3, 4])
        #expect(stub.kinds.filter { $0.hasPrefix("threads:") } == ["threads:5"])
    }

    @Test("the same comment by another id is not passed on, also with the creator's display name")
    func otherAuthor() async throws {
        var pull = Fake.agent(5)
        pull.threads = [
            Fake.thread([
                Fake.comment(by: Fake.personID, name: "Agent Runner", Fake.status("ready")),
                Fake.comment(by: nil, name: "Agent Runner", Fake.status("ready")),
            ])
        ]

        let (_, updates) = try await read(pull)

        #expect(updates.first?.agent?.result == nil)
    }

    @Test("system and deleted comments and deleted threads are left out")
    func systemAndDeleted() async throws {
        var pull = Fake.agent(5)
        pull.threads = [
            Fake.thread([Fake.comment(by: Fake.agentID, Fake.status("ready"), type: "system")]),
            Fake.thread([Fake.comment(by: Fake.agentID, Fake.status("ready"), deleted: true)]),
            Fake.thread([Fake.comment(by: Fake.agentID, Fake.status("ready"))], deleted: true),
            Fake.thread([Fake.comment(by: Fake.agentID, Fake.status("needs-attention"))]),
        ]

        let (_, updates) = try await read(pull)

        #expect(updates.first?.agent?.result == .needsAttention)
    }

    @Test("no threads request for a pull request from a fork, a Renovate one or one without a creator id")
    func noThreadsRequest() async throws {
        var noID = Fake.agent(7)
        noID.authorID = nil
        let repository = Repo(
            "app", in: "Web", pullRequests: [Fake.agent(5, fromFork: true), Pull(id: 6), noID])
        let (stub, updates) = try await read(Pull(id: 0), in: repository)

        #expect(updates.map(\.number) == [5, 6, 7])
        #expect(stub.kinds.filter { $0.hasPrefix("threads:") }.isEmpty)
        #expect(updates.first { $0.number == 5 }?.agent == AgentInfo())
    }

    @Test("a fork that only the detail reveals gets no threads request and no comments")
    func forkOnlyInDetail() async throws {
        var pull = Fake.agent(5, fromFork: true)
        pull.forkOnlyInDetail = true
        pull.threads = [Fake.thread([Fake.comment(by: Fake.agentID, Fake.status("ready"))])]

        let (stub, updates) = try await read(pull)

        #expect(updates.map(\.number) == [5])
        #expect(stub.kinds.filter { $0.hasPrefix("threads:") }.isEmpty)
        #expect(updates.first?.agent == AgentInfo())
    }
}
