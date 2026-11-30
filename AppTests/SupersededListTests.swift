import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

/// Level 2 of the agent convention in the list model.
@MainActor
@Suite("Pull request list model: replaced pull requests")
struct SupersededListTests {
    @Test("pull requests that the agent replaces are folded under its pull request and do not count")
    func supersededAreFolded() async throws {
        // The agent pull request of the mock list (409) now says that it replaces 405 and 398.
        let list = MockData.pullRequests(now: testNow).map { pullRequest -> UpdatePullRequest in
            guard pullRequest.number == 409 else { return pullRequest }
            return UpdatePullRequest(
                id: pullRequest.id, repository: pullRequest.repository, number: pullRequest.number,
                title: pullRequest.title, webURL: pullRequest.webURL, author: pullRequest.author,
                createdAt: pullRequest.createdAt, updatedAt: pullRequest.updatedAt, isDraft: pullRequest.isDraft,
                origin: pullRequest.origin, updates: pullRequest.updates, updateType: pullRequest.updateType,
                isSecurity: pullRequest.isSecurity, ci: pullRequest.ci, review: pullRequest.review,
                mergeable: pullRequest.mergeable,
                agent: AgentInfo(result: .needsAttention, supersedes: [405, 398, 9999])
            )
        }
        let model = PullRequestListModel(
            adapter: MockAdapter(pullRequests: list), isMock: true, cache: NoListCache(), links: NoLinkOpener(),
            now: { testNow })

        await model.refresh()

        let agent = try #require(list.first { $0.number == 409 })
        #expect(model.groups.first?.pullRequests.map(\.number) == [412, 409])
        #expect(model.superseded[agent.id]?.map(\.number) == [405, 398])
        #expect(model.totalCount == 8)
        #expect(model.counter == MockData.needsReviewCount - 2)
        #expect(model.status == .attention)
    }
}
