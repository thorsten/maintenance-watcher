import Foundation
import MaintenanceCore
import Testing

@Suite("Several accounts in one list")
struct AccountsOverviewTests {
    private let first = AccountID("a")
    private let second = AccountID("b")
    private let third = AccountID("c")
    private let time = Fixtures.now

    private func state(
        _ numbers: [Int] = [],
        at fetchedAt: Date? = Fixtures.now,
        ci: CIStatus = .passing,
        review: ReviewState = .reviewRequired,
        error: AdapterError? = nil
    ) -> AccountState {
        AccountState(
            pullRequests: numbers.map {
                Fixtures.pullRequest(number: $0, repository: "infra", ci: ci, review: review)
            },
            fetchedAt: fetchedAt,
            error: error
        )
    }

    @Test("the lists follow the order of the accounts")
    func order() {
        let overview = AccountsOverview(order: [second, first], states: [first: state([1, 2]), second: state([3])])

        #expect(overview.pullRequests.map(\.number) == [3, 1, 2])
    }

    @Test("a state of an account that is not configured is ignored")
    func unconfigured() {
        let overview = AccountsOverview(order: [first], states: [first: state([1]), second: state([2])])

        #expect(overview.pullRequests.map(\.number) == [1])
    }

    @Test("a pull request seen by two accounts appears once, the fresher copy")
    func fresherCopy() {
        let overview = AccountsOverview(
            order: [first, second],
            states: [
                first: state([1], at: time, ci: .passing),
                second: state([1], at: time.addingTimeInterval(60), ci: .failing),
            ]
        )

        #expect(overview.pullRequests.count == 1)
        #expect(overview.pullRequests.first?.ci == .failing)
    }

    @Test("with equal times the earlier account's copy is shown")
    func equalTimes() {
        let overview = AccountsOverview(
            order: [first, second],
            states: [first: state([1], at: time, ci: .passing), second: state([1], at: time, ci: .failing)]
        )

        #expect(overview.pullRequests.map(\.ci) == [.passing])
    }

    @Test("a copy without a time loses against one with a time")
    func copyWithoutTime() {
        let overview = AccountsOverview(
            order: [first, second],
            states: [first: state([1], at: nil, ci: .passing), second: state([1], at: time, ci: .failing)]
        )

        #expect(overview.pullRequests.map(\.ci) == [.failing])
    }

    @Test("a time in the future does not break the merge")
    func futureTime() {
        let future = time.addingTimeInterval(365 * 24 * 3600)
        let overview = AccountsOverview(
            order: [first, second],
            states: [first: state([1], at: future, ci: .passing), second: state([1], at: time, ci: .failing)]
        )

        #expect(overview.pullRequests.map(\.ci) == [.passing])
    }

    @Test("approved by any account counts as approved")
    func approvedByAny() {
        let overview = AccountsOverview(
            order: [first, second],
            states: [
                first: state([1], at: time.addingTimeInterval(60), review: .changesRequested),
                second: state([1], at: time, review: .approved),
            ]
        )

        #expect(overview.pullRequests.map(\.review) == [.approved])
        #expect(ReviewCounter.count(overview.pullRequests) == 0)
    }

    @Test("failures are listed in account order with the time of the kept list")
    func failures() {
        let overview = AccountsOverview(
            order: [first, second, third],
            states: [
                first: state([1], at: time, error: .auth),
                second: state([2]),
                third: state(at: nil, error: .auth),
            ]
        )

        #expect(
            overview.failures == [
                AccountsOverview.Failure(account: first, error: .auth, listFrom: time),
                AccountsOverview.Failure(account: third, error: .auth, listFrom: nil),
            ]
        )
    }

    @Test("the oldest fetch is the stalest list on screen")
    func oldestFetch() {
        let stale = time.addingTimeInterval(-600)
        let overview = AccountsOverview(
            order: [first, second, third],
            states: [first: state([1], at: stale), second: state([2], at: time), third: state(at: nil)]
        )
        let none = AccountsOverview(order: [first], states: [first: state(at: nil)])

        #expect(overview.oldestFetch == stale)
        #expect(none.oldestFetch == nil)
    }

    @Test("the first list of an account is marked")
    func firstList() {
        let overview = AccountsOverview(
            order: [first, second],
            states: [first: state([1]), second: state([2, 3])],
            previous: [first: state([1]), second: state(at: nil)]
        )

        #expect(overview.firstSeen == Set(state([2, 3]).pullRequests.map(\.id)))
    }

    @Test("an account that keeps failing marks nothing")
    func keepsFailing() {
        let failing = state(at: nil, error: .auth)
        let overview = AccountsOverview(order: [second], states: [second: failing], previous: [second: failing])

        #expect(overview.firstSeen.isEmpty)
    }
}
