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
    /// `fromFork` is what GitHub says about the pull request's head; `nil` leaves the field out.
    private func answers(comments: Stub.Answer?, fromFork: Bool? = false) throws -> [Stub.Answer] {
        let label: [String: Any] = ["name": "maintenance-agent"]
        var answers = try fullRefresh()
        answers[1] = try Fixture.candidatesPage(1) { nodes in
            nodes[0]["labels"] = ["nodes": [label]]
            nodes[0]["isCrossRepository"] = fromFork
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

    /// The recorded comments, with the agent's result changed and `edit` applied to the answer.
    private func commentsAnswer(
        result: String = "needs-attention",
        edit: (inout [String: Any]) throws -> Void = { _ in }
    ) throws -> Stub.Answer {
        let text = try #require(String(data: try Fixture.data("agent-comments"), encoding: .utf8))
            .replacingOccurrences(of: "needs-attention", with: result)
        var root = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        try edit(&root)
        return .to(.comments, .http(body: try JSONSerialization.data(withJSONObject: root)))
    }

    @Test("what a ready agent pull request replaces is folded in the overview")
    func foldsInTheOverview() async throws {
        let stub = Stub(try answers(comments: commentsAnswer(result: "ready")))

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: .default)
        let overview = PullRequestOverview(pullRequests: updates)

        let agent = try #require(updates.first { $0.number == agentNumber })
        #expect(overview.superseded[agent.id]?.map(\.number).sorted() == [456, 457])
        #expect(overview.totalCount == 12)
    }

    @Test("an agent pull request that needs attention folds nothing")
    func warningDoesNotFold() async throws {
        let stub = Stub(try answers(comments: Fixture.answer("agent-comments")))

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: .default)
        let overview = PullRequestOverview(pullRequests: updates)

        #expect(overview.superseded.isEmpty)
        #expect(overview.totalCount == 14)
        #expect(overview.needsAttention)
    }

    @Test(
        "the comments of a pull request from a fork are never read: anyone can open one",
        arguments: [true, nil] as [Bool?])
    func fromFork(fromFork: Bool?) async throws {
        // No answer for comments: a request for them would fail the test below.
        let stub = Stub(try answers(comments: nil, fromFork: fromFork))
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(stub.commentRequests.isEmpty)
        let agent = try #require(updates.first { $0.number == agentNumber })
        #expect(agent.origin == .agent)
        #expect(agent.agent == AgentInfo())
        #expect(PullRequestOverview(pullRequests: updates).superseded.isEmpty)
        let diagnostics = try #require(await adapter.lastDiagnostics())
        #expect(diagnostics.agentPullRequests == 1)
        #expect(diagnostics.agentStatusComments == 0)
        #expect(diagnostics.agentCommentsReadable == nil)
    }

    @Test("the newest hundred comments are asked for, so a late status comment is still found")
    func newestComments() {
        #expect(Queries.agentComments.contains("comments(last: 100)"))
        #expect(!Queries.agentComments.contains("comments(first:"))
    }

    @Test("an error that comes with the comments is reported in Diagnostics")
    func partialErrors() async throws {
        let comments = try commentsAnswer { root in
            root["errors"] = [["type": "FORBIDDEN", "message": "Resource protected by organization SAML enforcement."]]
        }
        let adapter = makeAdapter(Stub(try answers(comments: comments)))

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.first { $0.number == agentNumber }?.agent?.result == .needsAttention)
        let diagnostics = try #require(await adapter.lastDiagnostics())
        #expect(diagnostics.partialErrors == ["Resource protected by organization SAML enforcement."])
    }

    @Test("a pull request whose comments come back empty-handed counts as unreadable")
    func commentsWithheld() async throws {
        let comments = try commentsAnswer { root in
            var payload = try #require(root["data"] as? [String: Any])
            var nodes = try #require(payload["nodes"] as? [[String: Any]])
            nodes[0]["comments"] = NSNull()
            payload["nodes"] = nodes
            root["data"] = payload
            root["errors"] = [["type": "FORBIDDEN", "message": "Resource not accessible."]]
        }
        let adapter = makeAdapter(Stub(try answers(comments: comments)))

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.first { $0.number == agentNumber }?.agent == AgentInfo())
        let diagnostics = try #require(await adapter.lastDiagnostics())
        #expect(diagnostics.agentCommentsReadable == false)
        #expect(diagnostics.partialErrors == ["Resource not accessible."])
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
