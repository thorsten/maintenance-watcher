import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

/// Level 2 of the agent convention: the status comment of agent-prepared pull requests.
@Suite("GitHub adapter: agent status")
struct AgentStatusTests {
    /// The first recorded update, marked as agent-prepared in both steps.
    private let agentNumber = 458

    /// A full refresh in which the first update carries the agent label, followed by `comments`.
    private func answers(comments: Stub.Answer?) throws -> [Stub.Answer] {
        let label: [String: Any] = ["name": "maintenance-agent"]
        var answers = try fullRefresh()
        answers[1] = try Fixture.candidatesPage(1) { nodes in
            nodes[0]["labels"] = ["nodes": [label]]
        }
        answers[6] = try Fixture.details { nodes in
            guard var first = nodes[0] as? [String: Any] else { return }
            first["labels"] = ["nodes": [label]]
            nodes[0] = first
        }
        if let comments {
            answers.append(comments)
        }
        return answers
    }

    @Test("the status comment of an agent pull request is read, and only the comments of agent pull requests")
    func readsTheStatus() async throws {
        let stub = Stub(try answers(comments: Fixture.answer("agent-comments")))
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        let agent = try #require(updates.first { $0.number == agentNumber })
        #expect(agent.origin == .agent)
        // The comment of the pull request's author counts; the newer ones of a stranger and of a deleted
        // account do not.
        #expect(agent.agent?.result == .needsAttention)
        #expect(agent.agent?.supersedes == [457, 456])
        #expect(agent.agent?.costUSD == 0.42)
        #expect(agent.agent?.summary == "Merged two Dependabot updates; one test still fails.")
        #expect(agent.agent?.duration == 448)
        #expect(updates.count { $0.agent != nil } == 1)

        // One more request, for that one pull request.
        #expect(stub.requests.count == 9)
        #expect(stub.commentRequests.count == 1)
        #expect(stub.commentRequests.first?.ids == [try Fixture.updateIDs()[0]])
        #expect(stub.commentRequests.first?.method == "POST")

        let diagnostics = try #require(await adapter.lastDiagnostics())
        #expect(diagnostics.agentPullRequests == 1)
        #expect(diagnostics.agentStatusComments == 1)
        #expect(diagnostics.agentCommentsReadable == true)
        #expect(diagnostics.requestCount == 9)
    }

    @Test("what the agent replaces is folded in the overview")
    func foldsInTheOverview() async throws {
        let stub = Stub(try answers(comments: Fixture.answer("agent-comments")))

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: .default)
        let overview = PullRequestOverview(pullRequests: updates)

        let agent = try #require(updates.first { $0.number == agentNumber })
        #expect(overview.superseded[agent.id]?.map(\.number).sorted() == [456, 457])
        #expect(overview.totalCount == 12)
        #expect(overview.needsAttention)
    }

    @Test("without agent pull requests no comments are asked for")
    func noAgentNoRequest() async throws {
        let stub = Stub(try fullRefresh())
        let adapter = makeAdapter(stub)

        _ = try await adapter.listUpdatePullRequests(in: .default)

        #expect(stub.commentRequests.isEmpty)
        let diagnostics = try #require(await adapter.lastDiagnostics())
        #expect(diagnostics.agentPullRequests == 0)
        #expect(diagnostics.agentCommentsReadable == nil)
    }

    @Test("when the comments cannot be read, the refresh still succeeds and the pull request has no status")
    func commentsFail() async throws {
        let stub = Stub(try answers(comments: .to(.comments, .http(status: 502, body: Data()))))
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.count == 14)
        let agent = try #require(updates.first { $0.number == agentNumber })
        #expect(agent.origin == .agent)
        #expect(agent.agent == AgentInfo())
        let diagnostics = try #require(await adapter.lastDiagnostics())
        #expect(diagnostics.agentPullRequests == 1)
        #expect(diagnostics.agentStatusComments == 0)
        #expect(diagnostics.agentCommentsReadable == false)
    }

    @Test("an agent pull request without a status comment stays at level 1")
    func noStatusComment() async throws {
        var root = try Fixture.object("agent-comments")
        var payload = try #require(root["data"] as? [String: Any])
        var nodes = try #require(payload["nodes"] as? [[String: Any]])
        nodes[0]["comments"] = ["nodes": [[String: Any]]()]
        payload["nodes"] = nodes
        root["data"] = payload
        let stub = Stub(
            try answers(comments: .to(.comments, .http(body: try JSONSerialization.data(withJSONObject: root)))))
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.first { $0.number == agentNumber }?.agent == AgentInfo())
        let diagnostics = try #require(await adapter.lastDiagnostics())
        #expect(diagnostics.agentStatusComments == 0)
        #expect(diagnostics.agentCommentsReadable == true)
    }
}
