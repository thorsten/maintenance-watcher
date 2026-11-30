import MaintenanceCore
import Testing

@Suite("Grouping by repository")
struct RepositoryGroupTests {
    @Test("groups by repository and keeps the order of first appearance")
    func groupsInOrderOfFirstAppearance() {
        let pullRequests = [
            Fixtures.pullRequest(number: 1, repository: "storefront"),
            Fixtures.pullRequest(number: 2, repository: "infra"),
            Fixtures.pullRequest(number: 3, repository: "storefront"),
        ]

        let groups = RepositoryGroup.grouping(pullRequests)

        #expect(groups.map(\.repository.name) == ["storefront", "infra"])
        #expect(groups.map { $0.pullRequests.map(\.number) } == [[1, 3], [2]])
    }

    @Test("each group reports its share of the counter")
    func groupCounter() {
        let groups = RepositoryGroup.grouping([
            Fixtures.pullRequest(number: 1),
            Fixtures.pullRequest(number: 2, isDraft: true),
            Fixtures.pullRequest(number: 3, review: .approved),
        ])

        #expect(groups.count == 1)
        #expect(groups.first?.needsReviewCount == 1)
    }

    @Test("an empty list gives no groups")
    func emptyList() {
        #expect(RepositoryGroup.grouping([]).isEmpty)
    }
}
