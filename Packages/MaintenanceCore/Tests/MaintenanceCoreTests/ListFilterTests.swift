import Foundation
import MaintenanceCore
import Testing

@Suite("List filter (F6)")
struct ListFilterTests {
    private let list = MockData.pullRequests(now: Fixtures.now)

    private func numbers(_ filter: ListFilter) -> [Int] {
        filter.apply(to: list).map(\.number).sorted()
    }

    @Test("an empty filter lets everything through")
    func empty() {
        #expect(ListFilter.none.isEmpty)
        #expect(ListFilter(text: "   ").isEmpty)
        #expect(numbers(.none).count == 10)
    }

    @Test("by update type")
    func updateType() {
        #expect(numbers(ListFilter(updateTypes: [.major])) == [83, 398])
        #expect(numbers(ListFilter(updateTypes: [.digest, .unknown])) == [27, 85])
    }

    @Test("by CI status")
    func ciStatus() {
        #expect(numbers(ListFilter(ciStatuses: [.failing])) == [150, 398])
        #expect(numbers(ListFilter(ciStatuses: [.pending, .none])) == [27, 31, 85, 88])
    }

    @Test("by origin")
    func origin() {
        #expect(numbers(ListFilter(origins: [.agent])) == [409])
        #expect(numbers(ListFilter(origins: [.renovate, .unknown])) == [27, 85, 88])
    }

    @Test("security only")
    func securityOnly() {
        #expect(numbers(ListFilter(securityOnly: true)) == [412])
    }

    @Test("text matches repository and package, without regard to case")
    func text() {
        #expect(numbers(ListFilter(text: "billing")) == [83, 85, 88])
        #expect(numbers(ListFilter(text: "ACME/INFRA")) == [150])
        #expect(numbers(ListFilter(text: "symfony")) == [405, 409])
        #expect(numbers(ListFilter(text: " Eslint ")) == [150])
        #expect(numbers(ListFilter(text: "no such thing")).isEmpty)
        // The title is not searched: "Bump" is in most titles.
        #expect(numbers(ListFilter(text: "bump")).isEmpty)
    }

    @Test("criteria combine with AND")
    func combined() {
        #expect(numbers(ListFilter(updateTypes: [.major], ciStatuses: [.failing])) == [398])
        #expect(numbers(ListFilter(origins: [.dependabot], text: "storefront")) == [398, 405, 412])
        #expect(numbers(ListFilter(updateTypes: [.patch], securityOnly: true, text: "guzzle")) == [412])
        #expect(numbers(ListFilter(origins: [.agent], securityOnly: true)).isEmpty)
    }

    @Test("the filter narrows the list, never the counter or the attention state")
    func overview() {
        let all = PullRequestOverview(pullRequests: list)
        let filtered = PullRequestOverview(pullRequests: list, filter: ListFilter(origins: [.renovate]))

        #expect(filtered.shownCount == 2)
        #expect(filtered.groups.map(\.repository.name) == ["billing-api"])
        #expect(filtered.counter == all.counter)
        #expect(filtered.totalCount == all.totalCount)
        #expect(filtered.needsAttention)
        #expect(filtered.unfiltered.count == 10)
        #expect(all.shownCount == 10)
    }

    @Test("ignored items are gone before the filter is applied")
    func withIgnoreList() {
        let overview = PullRequestOverview(
            pullRequests: list, ignoring: IgnoreList(repositories: ["acme/storefront"]),
            filter: ListFilter(updateTypes: [.major])
        )

        #expect(overview.pullRequests.map(\.number) == [83])
        #expect(overview.totalCount == 6)
    }

    @Test("survives a JSON round trip")
    func codable() throws {
        let filter = ListFilter(
            updateTypes: [.major], ciStatuses: [.failing], origins: [.agent], securityOnly: true, text: "x")

        #expect(try JSONDecoder().decode(ListFilter.self, from: JSONEncoder().encode(filter)) == filter)
    }

    @Test("the text finds a nested path by a part of it")
    func nestedPath() {
        let gitLab = MockData.gitLabAccount(now: Fixtures.now)
        let found = ListFilter(text: "tools/cli").apply(to: gitLab)

        #expect(!found.isEmpty)
        #expect(found.allSatisfy { $0.repository.fullName == "platform/tools/cli" })
        #expect(found.count < gitLab.count)
    }
}
