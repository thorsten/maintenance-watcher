import MaintenanceCore
import Testing

/// Criterion 2 in one list: the menu bar counter is `PullRequestOverview.counter`
/// (`PullRequestListModel.counter`, shown by the status item).
@Suite("The counter with every exclusion at once")
struct CombinedCounterTests {
    /// Each exclusion has one cause that a test can remove.
    private struct Causes {
        var draft = true
        var approved = true
        var ignoredRepository = true
        var superseded = true
    }

    private func overview(_ causes: Causes) -> PullRequestOverview {
        let pullRequests = [
            // Countable, one with failed CI.
            Fixtures.pullRequest(number: 1),
            Fixtures.pullRequest(number: 2, ci: .failing),
            // Not countable, each for one reason.
            Fixtures.pullRequest(number: 3, isDraft: causes.draft),
            Fixtures.pullRequest(number: 4, review: causes.approved ? .approved : .reviewRequired),
            Fixtures.pullRequest(number: 5, repository: "docs"),
            // Replaced by the agent pull request below (number 10); the agent pull request itself counts.
            Fixtures.pullRequest(number: 6),
            Fixtures.pullRequest(
                number: 10, origin: .agent,
                agent: AgentInfo(result: .ready, supersedes: causes.superseded ? [6] : [])),
        ]
        let ignoring = IgnoreList(repositories: causes.ignoredRepository ? ["acme/docs"] : [])
        return PullRequestOverview(pullRequests: pullRequests, ignoring: ignoring)
    }

    @Test("two updates, one with failed CI, and the agent pull request count; the four others do not")
    func everyExclusion() {
        let overview = overview(Causes())

        #expect(overview.counter == 3)
        #expect(overview.pullRequests.map(\.number).sorted() == [1, 2, 3, 4, 10])
        #expect(overview.superseded.values.flatMap { $0 }.map(\.number) == [6])
    }

    @Test("removing one cause at a time raises the counter by one")
    func oneCauseAtATime() {
        var noDraft = Causes()
        noDraft.draft = false
        var notApproved = Causes()
        notApproved.approved = false
        var notIgnored = Causes()
        notIgnored.ignoredRepository = false
        var notSuperseded = Causes()
        notSuperseded.superseded = false

        #expect(overview(noDraft).counter == 4)
        #expect(overview(notApproved).counter == 4)
        #expect(overview(notIgnored).counter == 4)
        #expect(overview(notSuperseded).counter == 4)
    }
}
