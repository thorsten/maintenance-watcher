import MaintenanceCore
import Testing

@Suite("Review counter (F5)")
struct ReviewCounterTests {
    @Test("counts open, non-draft pull requests that the owner has not approved")
    func countsPullRequestsThatNeedReview() {
        let pullRequests = [
            Fixtures.pullRequest(number: 1, review: .reviewRequired),
            Fixtures.pullRequest(number: 2, review: .none),
            Fixtures.pullRequest(number: 3, review: .changesRequested),
            Fixtures.pullRequest(number: 4, review: .approved),
            Fixtures.pullRequest(number: 5, isDraft: true),
        ]

        #expect(ReviewCounter.count(pullRequests) == 3)
    }

    @Test("counts regardless of CI status", arguments: CIStatus.allCases)
    func ignoresCIStatus(ci: CIStatus) {
        #expect(ReviewCounter.count([Fixtures.pullRequest(ci: ci)]) == 1)
    }

    @Test("is zero for an empty list")
    func emptyList() {
        #expect(ReviewCounter.count([]) == 0)
    }
}
