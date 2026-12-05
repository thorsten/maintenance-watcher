import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

/// Anyone can open a pull request from a fork under a bot's branch name. Such a branch sets no origin.
@Suite("Azure DevOps adapter: pull requests from forks")
struct ForkTests {
    private typealias Fake = FakeAzureDevOps

    private func numbers(_ pulls: [Fake.PullRequest]) async throws -> [Int] {
        let fake = Fake([Fake.Repository("app", in: "Web", pullRequests: pulls)])
        return try await makeAdapter(fake.stub()).listUpdatePullRequests(in: .default).map(\.number).sorted()
    }

    @Test("a bot's branch name counts in the repository itself, not from a fork")
    func branchFromFork() async throws {
        var fromFork = Fake.PullRequest(id: 2)
        fromFork.fromFork = true
        // The list says nothing about the fork; the detail does.
        var seenInDetail = Fake.PullRequest(id: 3)
        seenInDetail.fromFork = true
        seenInDetail.forkOnlyInDetail = true
        // A label is the repository's own: it counts wherever the branch is.
        var labelled = Fake.PullRequest(id: 4)
        labelled.fromFork = true
        labelled.labels = ["dependencies"]

        #expect(try await numbers([Fake.PullRequest(id: 1), fromFork, seenInDetail, labelled]) == [1, 4])
    }
}
