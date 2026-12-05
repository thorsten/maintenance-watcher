import Foundation
import MaintenanceCore
import Testing

@testable import GitLabAdapter

/// Anyone can open a merge request from a fork under a bot's branch name. Such a branch sets no origin.
@Suite("GitLab adapter: merge requests from forks")
struct ForkTests {
    private static let path = "platform/api"

    private static func byStranger(_ iid: Int, source: Int?) -> [String: Any] {
        FakeGitLab.mergeRequest(
            iid, in: path, title: "Update dependency lodash to v5 [security]", author: "mallory",
            branch: "renovate/lodash-5.x", sourceProjectId: source, targetProjectId: 7)
    }

    @Test("a stranger's branch counts in the project itself, not from a fork or without a source project")
    func branchFromFork() async throws {
        let gitlab = FakeGitLab([
            FakeGitLab.Project(
                path: Self.path,
                mergeRequests: [
                    Self.byStranger(20, source: 7), Self.byStranger(21, source: 99), Self.byStranger(22, source: nil),
                    // The bot's own merge request from its fork still counts: its author says what it is.
                    FakeGitLab.mergeRequest(23, in: Self.path, author: "renovate", sourceProjectId: 99),
                ])
        ])
        let adapter = makeAdapter(
            gitlab.stub(), limits: GitLabAdapter.Limits(mergeRequestPageSize: 50, maxConcurrentRequests: 1))

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number).sorted() == [20, 23])
        #expect(updates.allSatisfy { $0.origin == .renovate })
    }
}
