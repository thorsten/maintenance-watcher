import Foundation
import MaintenanceCore
import Testing

@Suite("Ignore list and overview (F5, F10)")
struct IgnoreListTests {
    private let pullRequests = [
        Fixtures.pullRequest(number: 1, repository: "storefront", packages: ["vite"]),
        Fixtures.pullRequest(number: 2, repository: "storefront", packages: ["eslint", "globals"]),
        Fixtures.pullRequest(number: 3, repository: "infra", packages: ["vite"]),
        Fixtures.pullRequest(number: 4, repository: "infra", packages: []),
        Fixtures.pullRequest(number: 5, repository: "docs", isDraft: true),
        Fixtures.pullRequest(number: 6, repository: "docs", review: .approved),
    ]

    @Test("an empty ignore list hides nothing")
    func empty() {
        #expect(IgnoreList.empty.visible(pullRequests).count == 6)
    }

    @Test("an ignored repository is hidden, whatever the case of its name")
    func repository() {
        let ignoreList = IgnoreList(repositories: ["ACME/Infra"])

        #expect(ignoreList.visible(pullRequests).map(\.number) == [1, 2, 5, 6])
    }

    @Test("an ignored package hides the pull requests that update only that package")
    func package() {
        let ignoreList = IgnoreList(packages: ["vite"])

        #expect(ignoreList.visible(pullRequests).map(\.number) == [2, 4, 5, 6])
    }

    @Test("a grouped update stays visible until every package in it is ignored")
    func groupedUpdate() {
        #expect(!IgnoreList(packages: ["eslint"]).hides(pullRequests[1]))
        #expect(IgnoreList(packages: ["eslint", "globals"]).hides(pullRequests[1]))
    }

    @Test("a pull request without parsed packages is never hidden by a package rule")
    func unparsed() {
        #expect(!IgnoreList(packages: ["vite", ""]).hides(pullRequests[3]))
    }

    @Test("hidden items do not count")
    func counter() {
        #expect(ReviewCounter.count(pullRequests) == 4)
        #expect(ReviewCounter.count(pullRequests, ignoring: IgnoreList(packages: ["vite"])) == 2)
        #expect(ReviewCounter.count(pullRequests, ignoring: IgnoreList(repositories: ["acme/storefront"])) == 2)
    }

    @Test("the overview shows, groups and counts only visible pull requests")
    func overview() {
        let overview = PullRequestOverview(
            pullRequests: pullRequests, ignoring: IgnoreList(repositories: ["acme/docs"]))

        #expect(overview.totalCount == 4)
        #expect(overview.counter == 4)
        #expect(Set(overview.groups.map(\.repository.name)) == ["storefront", "infra"])
        #expect(overview.pullRequests.count == 4)
        #expect(PullRequestOverview.empty.groups.isEmpty)
        #expect(PullRequestOverview.empty.counter == 0)
    }

    @Test("the overview asks for attention when a security update or failed CI is visible")
    func needsAttention() {
        let quiet = [Fixtures.pullRequest(number: 1), Fixtures.pullRequest(number: 2, ci: .pending)]
        let security = Fixtures.pullRequest(number: 3, repository: "infra", isSecurity: true)
        let failing = Fixtures.pullRequest(number: 4, repository: "docs", ci: .failing)

        #expect(!PullRequestOverview(pullRequests: quiet).needsAttention)
        #expect(!PullRequestOverview.empty.needsAttention)
        #expect(PullRequestOverview(pullRequests: quiet + [security]).needsAttention)
        #expect(PullRequestOverview(pullRequests: quiet + [failing]).needsAttention)
        // A hidden pull request does not ask for attention.
        let hidden = IgnoreList(repositories: ["acme/infra"])
        #expect(!PullRequestOverview(pullRequests: quiet + [security], ignoring: hidden).needsAttention)
    }

    @Test("survives a JSON round trip")
    func codable() throws {
        let ignoreList = IgnoreList(repositories: ["acme/infra"], packages: ["vite"])
        let data = try JSONEncoder().encode(ignoreList)

        #expect(try JSONDecoder().decode(IgnoreList.self, from: data) == ignoreList)
    }

    @Test("an ignore entry with a three-part path hides that repository, whatever its case")
    func nestedRepository() {
        let list = MockData.gitLabAccount(now: Fixtures.now)
        let hidden = IgnoreList(repositories: ["Platform/Tools/CLI"]).visible(list)

        #expect(hidden.count < list.count)
        #expect(!hidden.contains { $0.repository.fullName == "platform/tools/cli" })
        #expect(IgnoreList(repositories: ["tools/cli"]).visible(list).count == list.count)
    }
}
