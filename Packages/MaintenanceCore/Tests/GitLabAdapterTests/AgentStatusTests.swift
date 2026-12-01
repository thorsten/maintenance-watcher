import Foundation
import MaintenanceCore
import Testing

@testable import GitLabAdapter

/// Level 2 of the agent convention: the status note of agent-prepared merge requests.
@Suite("GitLab adapter: agent status")
struct AgentStatusTests {
    private static let path = "platform/api"
    private static let agent = "agent-runner"

    private static func agentMergeRequest(_ iid: Int, source: Int? = 7, target: Int? = 7) -> [String: Any] {
        FakeGitLab.mergeRequest(
            iid, in: path, title: "Update all dependencies", author: agent, branch: "maintenance/update-all",
            labels: ["maintenance-agent"], sourceProjectId: source, targetProjectId: target)
    }

    /// Agent merge requests from the project itself (10), from a fork (11) and without a source project (12),
    /// a merge request by a person (13) and a Renovate update (14). Merge request 10 carries the agent's
    /// status note among others.
    private func instance() -> FakeGitLab {
        let gitlab = FakeGitLab([
            FakeGitLab.Project(
                path: Self.path,
                mergeRequests: [
                    Self.agentMergeRequest(10), Self.agentMergeRequest(11, source: 99),
                    Self.agentMergeRequest(12, source: nil), FakeGitLab.feature(13, in: Self.path),
                    FakeGitLab.mergeRequest(14, in: Self.path),
                ])
        ])
        gitlab.notes["\(Self.path)!10"] = [
            FakeGitLab.note(by: Self.agent, FakeGitLab.status("needs-attention"), at: "2026-11-30T10:00:00Z"),
            // Newer, but by someone else, by a deleted account, or written by GitLab itself: never the status.
            FakeGitLab.note(by: "someone-else", FakeGitLab.status("ready"), at: "2026-11-30T11:00:00Z"),
            FakeGitLab.note(by: nil, FakeGitLab.status("ready"), at: "2026-11-30T11:30:00Z"),
            FakeGitLab.note(by: Self.agent, FakeGitLab.status("ready"), at: "2026-11-30T12:00:00Z", system: true),
        ]
        return gitlab
    }

    private let limits = GitLabAdapter.Limits(mergeRequestPageSize: 50, maxConcurrentRequests: 1)

    @Test("the status note of an agent merge request from the project itself is read, and only its notes")
    func readsTheStatus() async throws {
        let stub = instance().stub()
        let adapter = makeAdapter(stub, limits: limits)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number) == [10, 11, 12, 14])
        let agent = try #require(updates.first { $0.number == 10 })
        #expect(agent.origin == .agent)
        #expect(agent.agent?.result == .needsAttention)
        // From a fork, or with no source project: anyone could have opened it, so no status is read.
        #expect(updates.first { $0.number == 11 }?.agent == AgentInfo())
        #expect(updates.first { $0.number == 12 }?.agent == AgentInfo())

        #expect(stub.notesRequests.count == 1)
        let request = try #require(stub.notesRequests.first)
        #expect(request.variables["path"] as? String == Self.path)
        #expect(request.variables["iids"] as? [String] == ["10"])
        #expect(request.variables["first"] as? Int == 1)

        let diagnostics = try #require(await adapter.refreshDiagnostics())
        #expect(diagnostics.agentPullRequests == 3)
        #expect(diagnostics.agentStatusComments == 1)
        #expect(diagnostics.agentCommentsReadable == true)
        #expect(diagnostics.requestCount == 4)
    }

    @Test("without agent merge requests from the project itself no notes are asked for")
    func noNotesRequest() async throws {
        let gitlab = instance()
        gitlab.projects[0].mergeRequests.removeFirst()
        let stub = gitlab.stub()
        let adapter = makeAdapter(stub, limits: limits)

        _ = try await adapter.listUpdatePullRequests(in: .default)

        #expect(stub.notesRequests.isEmpty)
        #expect(await adapter.refreshDiagnostics()?.agentCommentsReadable == nil)
    }

    @Test("when the notes cannot be read, the list is intact and the merge request has no status")
    func notesFail() async throws {
        let gitlab = instance()
        gitlab.intercept = { $0.query == Queries.notes ? .http(status: 502, body: Data()) : nil }
        let adapter = makeAdapter(gitlab.stub(), limits: limits)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number) == [10, 11, 12, 14])
        #expect(updates.first { $0.number == 10 }?.agent == AgentInfo())
        let diagnostics = try #require(await adapter.refreshDiagnostics())
        #expect(diagnostics.agentStatusComments == 0)
        #expect(diagnostics.agentCommentsReadable == false)
    }

    @Test("a project GitLab does not show in the notes answer counts as unreadable")
    func notesProjectMissing() async throws {
        let gitlab = instance()
        gitlab.intercept = { request in
            request.query == Queries.notes
                ? FakeGitLab.json(["data": ["project": NSNull()], "errors": [["message": "Not found."]]]) : nil
        }
        let adapter = makeAdapter(gitlab.stub(), limits: limits)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.first { $0.number == 10 }?.agent == AgentInfo())
        let diagnostics = try #require(await adapter.refreshDiagnostics())
        #expect(diagnostics.agentCommentsReadable == false)
        #expect(diagnostics.partialErrors == ["Not found."])
    }

    @Test("notes are asked for at most fifty merge requests at a time")
    func notesBatches() async throws {
        let gitlab = FakeGitLab([
            FakeGitLab.Project(path: Self.path, mergeRequests: (1...51).map { Self.agentMergeRequest($0) })
        ])
        let stub = gitlab.stub()
        let limits = GitLabAdapter.Limits(mergeRequestPageSize: 100, maxConcurrentRequests: 1)

        let updates = try await makeAdapter(stub, limits: limits).listUpdatePullRequests(in: .default)

        #expect(updates.count == 51)
        #expect(stub.notesRequests.map { ($0.variables["iids"] as? [String])?.count } == [50, 1])
        #expect(stub.notesRequests.map { $0.variables["first"] as? Int } == [50, 1])
        #expect(Queries.notesBatchSize == 50)
    }
}
