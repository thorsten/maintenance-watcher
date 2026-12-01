import Foundation
import MaintenanceCore
import Testing

@Suite("Grouping by repository")
struct RepositoryGroupTests {
    @Test("groups by repository and sorts each group by F4")
    func groupsAndSorts() {
        let groups = RepositoryGroup.grouping([
            Fixtures.pullRequest(number: 1, repository: "storefront", hoursOld: 1, ci: .failing),
            Fixtures.pullRequest(number: 2, repository: "infra", hoursOld: 5),
            Fixtures.pullRequest(number: 3, repository: "storefront", hoursOld: 2, isSecurity: true),
            Fixtures.pullRequest(number: 4, repository: "storefront", hoursOld: 9),
        ])

        #expect(groups.map(\.repository.name) == ["storefront", "infra"])
        #expect(groups.map { $0.pullRequests.map(\.number) } == [[3, 4, 1], [2]])
    }

    @Test("the most urgent repository comes first")
    func groupOrder() {
        let groups = RepositoryGroup.grouping([
            Fixtures.pullRequest(number: 1, repository: "alpha", hoursOld: 1, ci: .failing),
            Fixtures.pullRequest(number: 2, repository: "bravo", hoursOld: 1, ci: .passing),
            Fixtures.pullRequest(number: 3, repository: "charlie", hoursOld: 1, origin: .agent),
            Fixtures.pullRequest(number: 4, repository: "delta", hoursOld: 1, isSecurity: true, ci: .failing),
            Fixtures.pullRequest(number: 5, repository: "echo", hoursOld: 30, ci: .passing),
            Fixtures.pullRequest(number: 6, repository: "alpha", hoursOld: 99, ci: .pending),
        ])

        #expect(groups.map(\.repository.name) == ["delta", "charlie", "echo", "bravo", "alpha"])
    }

    @Test("repositories that are equal on every rule are ordered by name")
    func tieBreak() {
        let groups = RepositoryGroup.grouping([
            Fixtures.pullRequest(number: 1, repository: "zulu"),
            Fixtures.pullRequest(number: 1, repository: "Alpha"),
            Fixtures.pullRequest(number: 1, repository: "mike"),
        ])

        #expect(groups.map(\.repository.name) == ["Alpha", "mike", "zulu"])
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

    private func group(host: String, owner: String = "acme", name: String = "storefront") -> RepositoryGroup {
        let url = URL(fileURLWithPath: "/\(host)/\(owner)/\(name)")
        return RepositoryGroup(
            repository: RepositoryRef(host: host, owner: owner, name: name, webURL: url), pullRequests: [])
    }

    @Test("a repository name on two hosts is ambiguous")
    func ambiguousNames() {
        let onGitHub = group(host: "github.com")
        let onEnterprise = group(host: "ghe.example.com", owner: "Acme", name: "Storefront")
        let other = group(host: "github.com", name: "infra")

        let ambiguous = RepositoryGroup.ambiguous([onGitHub, other, onEnterprise])

        #expect(ambiguous == [onGitHub.repository, onEnterprise.repository])
    }

    @Test("one host gives no ambiguity")
    func noAmbiguity() {
        let groups = [group(host: "github.com"), group(host: "github.com", name: "infra")]

        #expect(RepositoryGroup.ambiguous(groups).isEmpty)
    }
}
