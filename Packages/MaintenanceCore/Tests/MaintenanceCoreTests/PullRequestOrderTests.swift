import MaintenanceCore
import Testing

@Suite("List order (F4)")
struct PullRequestOrderTests {
    @Test("security first, then agent-prepared, then CI green, then oldest first")
    func order() {
        let pullRequests = [
            Fixtures.pullRequest(number: 1, hoursOld: 1, ci: .failing),
            Fixtures.pullRequest(number: 2, hoursOld: 50, ci: .failing),
            Fixtures.pullRequest(number: 3, hoursOld: 2, ci: .passing),
            Fixtures.pullRequest(number: 4, hoursOld: 9, ci: .passing),
            Fixtures.pullRequest(number: 5, hoursOld: 1, origin: .agent, ci: .pending),
            Fixtures.pullRequest(number: 6, hoursOld: 3, origin: .agent, ci: .passing),
            Fixtures.pullRequest(number: 7, hoursOld: 1, isSecurity: true, ci: .failing),
            Fixtures.pullRequest(number: 8, hoursOld: 1, origin: .agent, isSecurity: true, ci: .failing),
            Fixtures.pullRequest(number: 9, hoursOld: 4, isSecurity: true, ci: .passing),
        ]

        #expect(PullRequestOrder.sorted(pullRequests).map(\.number) == [8, 9, 7, 6, 5, 4, 3, 2, 1])
    }

    @Test("pending and missing CI rank like failing: only green is preferred")
    func onlyGreenIsPreferred() {
        let pullRequests = [
            Fixtures.pullRequest(number: 1, hoursOld: 1, ci: .none),
            Fixtures.pullRequest(number: 2, hoursOld: 2, ci: .pending),
            Fixtures.pullRequest(number: 3, hoursOld: 3, ci: .failing),
            Fixtures.pullRequest(number: 4, hoursOld: 0, ci: .passing),
        ]

        #expect(PullRequestOrder.sorted(pullRequests).map(\.number) == [4, 3, 2, 1])
    }

    @Test("the order does not depend on the input order")
    func stable() {
        let pullRequests = (1...12).map {
            Fixtures.pullRequest(number: $0, repository: $0.isMultiple(of: 2) ? "a" : "b")
        }

        let sorted = PullRequestOrder.sorted(pullRequests).map(\.id)

        #expect(PullRequestOrder.sorted(pullRequests.reversed()).map(\.id) == sorted)
        #expect(PullRequestOrder.sorted(pullRequests.shuffled()).map(\.id) == sorted)
    }
}
