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
                agent: AgentInfo(result: .ready, supersedes: [405, 398, 9999])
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

    private func agentStatesModel() async -> PullRequestListModel {
        let model = PullRequestListModel(
            adapter: MockAdapter(pullRequests: MockData.agentStates(now: testNow)), isMock: true,
            cache: NoListCache(), links: NoLinkOpener(), now: { testNow })
        await model.refresh()
        return model
    }

    @Test("an agent row with a status expands, even when it updates one package only")
    func agentRowExpands() async throws {
        let model = await agentStatesModel()
        let failed = try #require(model.visibleRows.first { $0.number == 512 })
        #expect(failed.updates.count == 1)

        model.toggleExpanded(failed)
        #expect(model.isExpanded(failed))
        model.toggleExpanded(failed)
        #expect(!model.isExpanded(failed))
    }

    @Test("a bot row with one package still does not expand")
    func botRowDoesNotExpand() async throws {
        let model = await agentStatesModel()
        let bot = try #require(model.visibleRows.first { $0.number == 507 })

        model.toggleExpanded(bot)
        #expect(!model.isExpanded(bot))
    }

    @Test("with a warning nothing is folded and everything counts")
    func warningDoesNotFold() async throws {
        let model = await agentStatesModel()

        // 510 is ready and folds 505 and 498. 511 needs attention: 507 stays. 512 is a draft.
        #expect(model.visibleRows.map(\.number).sorted() == [507, 510, 511, 512])
        #expect(model.counter == 3)
        #expect(model.status == .attention)
    }
}
