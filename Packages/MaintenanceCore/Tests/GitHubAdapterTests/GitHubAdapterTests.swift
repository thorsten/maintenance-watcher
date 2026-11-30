import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

@Suite("GitHub adapter: refresh")
struct GitHubAdapterTests {
    private let ownScope = Scope(owners: ["octocat"])

    @Test("checkAuth reports the account")
    func checkAuth() async throws {
        let stub = Stub([try Fixture.answer("viewer")])

        let account = try await makeAdapter(stub).checkAuth()

        #expect(account == AccountInfo(login: "octocat", displayName: "The Octocat"))
        let request = try #require(stub.requests.first)
        #expect(request.url.absoluteString == "https://api.github.com/graphql")
        #expect(request.authorization == "bearer \(stub.token)")
        #expect(request.query == Queries.viewer)
    }

    @Test("a default refresh searches the account and every organisation, page by page")
    func defaultRefresh() async throws {
        let stub = Stub(try fullRefresh())
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        // Fifteen pull requests were fetched; the one opened by a person is not a dependency update.
        #expect(updates.count == 14)
        #expect(updates.allSatisfy { $0.origin == .dependabot })
        #expect(!updates.contains { $0.number == 263 })

        let requests = stub.requests
        #expect(requests.count == 7)
        #expect(
            requests.map { $0.variables["searchQuery"] as? String } == [
                nil,
                "is:pr is:open archived:false user:octocat",
                "is:pr is:open archived:false user:octocat",
                "is:pr is:open archived:false user:octocat",
                "is:pr is:open archived:false user:acme",
                "is:pr is:open archived:false user:widgets-inc",
                nil,
            ])
        // Pagination: each page asks for what follows the previous page's cursor.
        #expect(requests[1...3].map { $0.variables["after"] as? String } == [nil, "Y3Vyc29yOjU=", "Y3Vyc29yOjEw"])
        #expect(requests[1...3].allSatisfy { $0.variables["first"] as? Int == 5 })

        let diagnostics = try #require(await adapter.lastDiagnostics())
        #expect(diagnostics.owners == ["octocat", "acme", "widgets-inc"])
        #expect(diagnostics.requestCount == 7)
        #expect(diagnostics.fetchedPullRequests == 15)
        #expect(diagnostics.updatePullRequests == 14)
        #expect(diagnostics.skippedPullRequests == 0)
        #expect(diagnostics.securityAlertsReadable == true)
    }

    @Test("maps a recorded pull request onto the domain model")
    func mapsFields() async throws {
        let stub = Stub(try fullRefresh())
        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: .default)
        let pullRequest = try #require(updates.first { $0.number == 455 })

        #expect(pullRequest.id.description == "gitHub:github.com/openedx/api-doc-tools#455")
        #expect(pullRequest.repository.fullName == "openedx/api-doc-tools")
        #expect(pullRequest.repository.webURL.absoluteString == "https://github.com/openedx/api-doc-tools")
        #expect(pullRequest.webURL.absoluteString == "https://github.com/openedx/api-doc-tools/pull/455")
        #expect(pullRequest.title == "build(deps): bump requests from 2.32.5 to 2.33.0")
        #expect(pullRequest.author == "dependabot")
        #expect(pullRequest.updates == [PackageUpdate(ecosystem: "uv", name: "requests", from: "2.32.5", to: "2.33.0")])
        #expect(pullRequest.updateType == .minor)
        #expect(pullRequest.ci == .passing)
        #expect(pullRequest.review == .reviewRequired)
        #expect(pullRequest.mergeable == .unknown)
        #expect(!pullRequest.isDraft)
        #expect(!pullRequest.isSecurity)
        #expect(pullRequest.createdAt < pullRequest.updatedAt || pullRequest.createdAt == pullRequest.updatedAt)

        #expect(updates.first { $0.number == 261 }?.ci == .failing)
        #expect(updates.first { $0.number == 267 }?.ci == .pending)
        #expect(updates.first { $0.number == 119 }?.updates.count == 11)
        #expect(updates.first { $0.number == 119 }?.mergeable == .clean)
    }

    @Test("an empty result is an empty list")
    func emptyResult() async throws {
        let stub = Stub([try Fixture.answer("search-empty")])
        let adapter = makeAdapter(stub)

        #expect(try await adapter.listUpdatePullRequests(in: ownScope).isEmpty)
        // No account lookup when owners are given, and no alerts request without update pull requests.
        #expect(stub.requests.count == 1)
    }

    @Test("owners from the settings: switched-off and invalid ones are not searched")
    func ownersFromScope() async throws {
        let stub = Stub([try Fixture.answer("search-empty"), try Fixture.answer("search-empty")])
        let scope = Scope(
            owners: ["octocat", "Acme", "widgets-inc", "evil user:someone", ""], excludedOwners: ["acme"])

        _ = try await makeAdapter(stub).listUpdatePullRequests(in: scope)

        #expect(
            stub.requests.map { $0.variables["searchQuery"] as? String } == [
                "is:pr is:open archived:false user:octocat",
                "is:pr is:open archived:false user:widgets-inc",
            ])
    }

    @Test("owners are searched at the same time, and the result keeps the order of the owners")
    func concurrentSearches() async throws {
        let empty = try Fixture.answer("search-empty")
        let stub = Stub([empty, empty, empty, empty, empty])
        let adapter = makeAdapter(stub, maxConcurrentSearches: 3)
        let owners = ["alpha", "bravo", "charlie", "delta", "echo"]

        #expect(try await adapter.listUpdatePullRequests(in: Scope(owners: owners)).isEmpty)

        let searched = stub.requests.compactMap { $0.variables["searchQuery"] as? String }
        #expect(Set(searched) == Set(owners.map { "is:pr is:open archived:false user:\($0)" }))
        #expect(searched.count == 5)
        #expect(await adapter.lastDiagnostics()?.owners == owners)
    }

    @Test("extra repositories share one search; archived repositories can be included")
    func extraRepositories() async throws {
        let stub = Stub([try Fixture.answer("search-empty"), try Fixture.answer("search-empty")])
        func repository(_ owner: String, _ name: String, host: String = "github.com") -> RepositoryRef {
            RepositoryRef(host: host, owner: owner, name: name, webURL: URL(fileURLWithPath: "/"))
        }
        let scope = Scope(
            owners: ["octocat"],
            extraRepositories: [
                repository("vuejs", "core"),
                repository("backstage", "backstage"),
                repository("octocat", "already-covered"),
                repository("elsewhere", "repo", host: "gitlab.com"),
                repository("bad", "name with space"),
            ],
            includeArchived: true
        )

        _ = try await makeAdapter(stub).listUpdatePullRequests(in: scope)

        #expect(
            stub.requests.map { $0.variables["searchQuery"] as? String } == [
                "is:pr is:open user:octocat",
                "is:pr is:open repo:vuejs/core repo:backstage/backstage",
            ])
    }

    @Test("forks and archived repositories are left out unless the scope includes them")
    func forksAndArchived() async throws {
        func numbers(_ scope: Scope) async throws -> [Int] {
            let page = try Fixture.searchPage(2) { nodes in
                nodes[0].setRepositoryFlag("isFork")
                nodes[1].setRepositoryFlag("isArchived")
            }
            let stub = Stub([page, try Fixture.answer("search-empty"), try Fixture.answer("alerts-none")])
            return try await makeAdapter(stub).listUpdatePullRequests(in: scope).map(\.number)
        }

        #expect(try await numbers(Scope(owners: ["octocat"])) == [455, 454, 453])
        #expect(try await numbers(Scope(owners: ["octocat"], includeForks: true)) == [457, 455, 454, 453])
        #expect(try await numbers(Scope(owners: ["octocat"], includeForks: true, includeArchived: true)).count == 5)
    }

    @Test("a pull request that appears in two searches is listed once")
    func deduplicates() async throws {
        let single = try Fixture.searchPage(3) { nodes in nodes = Array(nodes.prefix(1)) }
        let stub = Stub([single, single, try Fixture.answer("alerts-none")])

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: Scope(owners: ["octocat", "acme"]))

        #expect(updates.map(\.number) == [260])
    }

    @Test("an open Dependabot alert marks the pull request it links to as a security update")
    func securityAlerts() async throws {
        let stub = Stub(try fullRefresh(alerts: "alerts-linked"))
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.filter(\.isSecurity).map(\.number) == [455])
        let alerts = try #require(stub.requests.last)
        #expect(alerts.query == Queries.securityAlerts(count: 3))
        #expect(alerts.variables["owner0"] as? String == "Apes-HDF")
        #expect(alerts.variables["name1"] as? String == "api-doc-tools")
        // One repository's alerts came back as null: the token may not read them.
        #expect(await adapter.lastDiagnostics()?.securityAlertsReadable == false)
    }

    @Test("without access to alerts the refresh still succeeds and the security label is the fallback")
    func alertsUnavailable() async throws {
        var answers = try fullRefresh()
        answers[1] = try Fixture.searchPage(1) { nodes in nodes[0].addLabel("security") }
        answers[6] = .http(status: 500, body: Data())
        let stub = Stub(answers)
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.count == 14)
        #expect(updates.filter(\.isSecurity).map(\.number) == [267])
        #expect(await adapter.lastDiagnostics()?.securityAlertsReadable == false)
    }

    @Test("reports the rate limit that GitHub sent with the last answer")
    func rateLimitStatus() async throws {
        let stub = Stub([try Fixture.answer("search-empty")])
        let adapter = makeAdapter(stub)
        #expect(await adapter.rateLimitStatus() == nil)

        _ = try await adapter.listUpdatePullRequests(in: ownScope)

        let status = try #require(await adapter.rateLimitStatus())
        #expect(status.limit == 5000)
        #expect(status.remaining == 4960)
        #expect(!status.isLow)
        #expect(RateLimitStatus(limit: 5000, remaining: 499, resetAt: recordingTime).isLow)
    }

    @Test("GitHub Enterprise Server uses the host's own GraphQL endpoint")
    func enterpriseHost() async throws {
        let stub = Stub([try Fixture.answer("viewer")])

        _ = try await makeAdapter(stub, host: "github.example.com").checkAuth()

        #expect(stub.requests.first?.url.absoluteString == "https://github.example.com/api/graphql")
    }

    @Test("a pull request that points to another host is dropped")
    func foreignHost() async throws {
        let page = try Fixture.searchPage(3) { nodes in
            nodes[0]["url"] = "https://evil.example.com/Apes-HDF/EBS/pull/260"
            nodes[1]["url"] = "http://github.com/Apes-HDF/EBS/pull/259"
        }
        let stub = Stub([page, try Fixture.answer("alerts-none")])
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: ownScope)

        #expect(updates.map(\.number) == [258, 119, 452])
        #expect(updates.allSatisfy { $0.webURL.scheme == "https" && $0.webURL.host == "github.com" })
        #expect(await adapter.lastDiagnostics()?.skippedPullRequests == 2)
    }
}

extension [String: Any] {
    fileprivate mutating func setRepositoryFlag(_ flag: String) {
        var repository = self["repository"] as? [String: Any] ?? [:]
        repository[flag] = true
        self["repository"] = repository
    }

    fileprivate mutating func addLabel(_ name: String) {
        var labels = self["labels"] as? [String: Any] ?? [:]
        labels["nodes"] = (labels["nodes"] as? [[String: Any]] ?? []) + [["name": name]]
        self["labels"] = labels
    }
}
