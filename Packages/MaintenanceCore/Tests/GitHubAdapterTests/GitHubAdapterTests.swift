import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

@Suite("GitHub adapter: refresh")
struct GitHubAdapterTests {
    private let ownScope = Scope(owners: ["octocat"])
    private let empty = "candidates-empty"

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

    @Test("a default refresh searches every owner page by page, then fetches the updates by id")
    func defaultRefresh() async throws {
        let stub = Stub(try fullRefresh())
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        // Fifteen pull requests were found; the one opened by a person is not a dependency update.
        #expect(updates.count == 14)
        #expect(updates.allSatisfy { $0.origin == .dependabot })
        #expect(updates.allSatisfy { $0.author == "dependabot" })

        let requests = stub.requests
        #expect(requests.count == 8)
        #expect(
            requests.prefix(6).map(\.query) == [
                Queries.viewer,
                Queries.candidates, Queries.candidates, Queries.candidates, Queries.candidates, Queries.candidates,
            ])
        // Details and alerts go out together, in either order.
        #expect(Set(requests.suffix(2).map(\.query)) == [Queries.details, Queries.securityAlerts(count: 2)])
        #expect(
            requests[1...5].map(\.searchQuery) == [
                "is:pr is:open archived:false user:octocat",
                "is:pr is:open archived:false user:octocat",
                "is:pr is:open archived:false user:octocat",
                "is:pr is:open archived:false user:acme",
                "is:pr is:open archived:false user:widgets-inc",
            ])
        // Pagination: each page asks for what follows the previous page's cursor.
        #expect(requests[1...3].map { $0.variables["after"] as? String } == [nil, "Y3Vyc29yOjU=", "Y3Vyc29yOjEw"])
        #expect(requests[1...3].allSatisfy { $0.variables["first"] as? Int == 5 })
        // Only the updates are fetched in full, in the order of the search.
        #expect(stub.detailRequests.first?.ids == (try Fixture.updateIDs()))

        let diagnostics = try #require(await adapter.lastDiagnostics())
        #expect(diagnostics.owners == ["octocat", "acme", "widgets-inc"])
        #expect(diagnostics.requestCount == 8)
        #expect(diagnostics.fetchedPullRequests == 15)
        #expect(diagnostics.updatePullRequests == 14)
        #expect(diagnostics.skippedPullRequests == 0)
        #expect(diagnostics.securityAlertsReadable == true)
        #expect(diagnostics.partialErrors.isEmpty)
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
        #expect(pullRequest.updates == [PackageUpdate(ecosystem: "uv", name: "requests", from: "2.32.5", to: "2.33.0")])
        #expect(pullRequest.updateType == .minor)
        #expect(pullRequest.ci == .passing)
        #expect(pullRequest.review == .reviewRequired)
        #expect(pullRequest.mergeable == .clean)
        #expect(!pullRequest.isDraft)
        #expect(!pullRequest.isSecurity)
        #expect(pullRequest.createdAt <= pullRequest.updatedAt)

        let grouped = try #require(updates.first { $0.number == 119 })
        #expect(grouped.repository.fullName == "webdevops/helm-azure-tpl")
        #expect(grouped.updates.count == 11)
        #expect(grouped.review == ReviewState.none)
    }

    @Test("an empty result is an empty list")
    func emptyResult() async throws {
        let stub = Stub([try Fixture.answer(empty)])
        let adapter = makeAdapter(stub)

        #expect(try await adapter.listUpdatePullRequests(in: ownScope).isEmpty)
        // No account lookup when owners are given; no details and no alerts without updates.
        #expect(stub.requests.count == 1)
    }

    @Test("owners from the settings: switched-off and invalid ones are not searched")
    func ownersFromScope() async throws {
        let stub = Stub([try Fixture.answer(empty), try Fixture.answer(empty)])
        let scope = Scope(
            owners: ["octocat", "Acme", "widgets-inc", "evil user:someone", ""], excludedOwners: ["acme"])

        _ = try await makeAdapter(stub).listUpdatePullRequests(in: scope)

        #expect(
            stub.requests.map(\.searchQuery) == [
                "is:pr is:open archived:false user:octocat",
                "is:pr is:open archived:false user:widgets-inc",
            ])
    }

    @Test("owners are searched at the same time")
    func concurrentSearches() async throws {
        let answer = try Fixture.answer(empty)
        let stub = Stub([answer, answer, answer, answer, answer])
        let adapter = makeAdapter(stub, limits: GitHubAdapter.Limits(searchPageSize: 5, maxConcurrentRequests: 3))
        let owners = ["alpha", "bravo", "charlie", "delta", "echo"]

        #expect(try await adapter.listUpdatePullRequests(in: Scope(owners: owners)).isEmpty)

        #expect(
            Set(stub.requests.compactMap(\.searchQuery))
                == Set(owners.map { "is:pr is:open archived:false user:\($0)" }))
        #expect(stub.requests.count == 5)
        #expect(await adapter.lastDiagnostics()?.owners == owners)
    }

    @Test("extra repositories share one search; archived repositories can be included")
    func extraRepositories() async throws {
        let stub = Stub([try Fixture.answer(empty), try Fixture.answer(empty)])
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
            stub.requests.map(\.searchQuery) == [
                "is:pr is:open user:octocat",
                "is:pr is:open repo:vuejs/core repo:backstage/backstage",
            ])
    }

    @Test("forks and archived repositories are left out unless the scope includes them")
    func forksAndArchived() async throws {
        func fetchedIDs(_ scope: Scope) async throws -> Int {
            let page = try Fixture.candidatesPage(3) { nodes in
                nodes[0].setRepositoryFlag("isFork")
                nodes[1].setRepositoryFlag("isArchived")
            }
            let stub = Stub([page, try Fixture.answer("details"), try Fixture.answer("alerts-none")])
            _ = try await makeAdapter(stub).listUpdatePullRequests(in: scope)
            return stub.detailRequests.first?.ids?.count ?? 0
        }

        // The page holds four updates and one pull request by a person.
        #expect(try await fetchedIDs(Scope(owners: ["octocat"])) == 2)
        #expect(try await fetchedIDs(Scope(owners: ["octocat"], includeForks: true)) == 3)
        #expect(try await fetchedIDs(Scope(owners: ["octocat"], includeForks: true, includeArchived: true)) == 4)
    }

    @Test("a pull request that appears in two searches is fetched once")
    func deduplicates() async throws {
        let page = try Fixture.answer("candidates-page-3")
        let stub = Stub([page, page, try Fixture.answer("details"), try Fixture.answer("alerts-none")])
        let adapter = makeAdapter(stub)

        _ = try await adapter.listUpdatePullRequests(in: Scope(owners: ["octocat", "acme"]))

        #expect(stub.detailRequests.first?.ids?.count == 4)
        #expect(await adapter.lastDiagnostics()?.fetchedPullRequests == 5)
    }

    @Test("details are fetched in batches, and the list keeps the order of the search")
    func detailBatches() async throws {
        func batch(_ range: Range<Int>) throws -> Stub.Answer {
            try Fixture.details { nodes in nodes = Array(nodes[range]) }
        }
        var answers = Array(try fullRefresh().prefix(6))
        answers += [try batch(0..<5), try batch(5..<10), try batch(10..<14), try Fixture.answer("alerts-none")]
        let stub = Stub(answers)
        let limits = GitHubAdapter.Limits(searchPageSize: 5, detailBatchSize: 5, maxConcurrentRequests: 1)

        let updates = try await makeAdapter(stub, limits: limits).listUpdatePullRequests(in: .default)

        #expect(stub.detailRequests.map { $0.ids?.count } == [5, 5, 4])
        #expect(stub.detailRequests.flatMap { $0.ids ?? [] } == (try Fixture.updateIDs()))
        #expect(updates.map(\.number) == [458, 457, 456, 455, 454, 453, 119, 452, 451, 450, 449, 448, 447, 446])
    }

    @Test("a pull request that was closed between the two steps is simply gone")
    func closedInBetween() async throws {
        var root = try Fixture.object("details")
        var payload = try #require(root["data"] as? [String: Any])
        var nodes = try #require(payload["nodes"] as? [Any])
        nodes[3] = NSNull()
        payload["nodes"] = nodes
        root["data"] = payload
        root["errors"] = [
            ["type": "NOT_FOUND", "message": "Could not resolve to a node with the global id of 'PR_x'."]
        ]
        var answers = try fullRefresh()
        answers[6] = .http(body: try JSONSerialization.data(withJSONObject: root))
        let adapter = makeAdapter(Stub(answers))

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.count == 13)
        #expect(!updates.contains { $0.number == 455 })
        #expect(await adapter.lastDiagnostics()?.skippedPullRequests == 0)
        #expect(await adapter.lastDiagnostics()?.partialErrors == [])
    }

    @Test("an open Dependabot alert marks the pull request it links to as a security update")
    func securityAlerts() async throws {
        let stub = Stub(try fullRefresh(alerts: "alerts-linked"))
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.filter(\.isSecurity).map(\.number) == [455])
        let alerts = try #require(stub.alertRequests.first)
        #expect(alerts.query == Queries.securityAlerts(count: 2))
        #expect(alerts.variables["owner0"] as? String == "openedx")
        #expect(alerts.variables["name0"] as? String == "api-doc-tools")
        #expect(alerts.variables["name1"] as? String == "helm-azure-tpl")
        // One repository's alerts came back as null: the token may not read them.
        #expect(await adapter.lastDiagnostics()?.securityAlertsReadable == false)
    }

    @Test("without access to alerts the refresh still succeeds and the security label is the fallback")
    func alertsUnavailable() async throws {
        var answers = try fullRefresh()
        answers[6] = try Fixture.details { nodes in
            var first = nodes[0] as? [String: Any] ?? [:]
            first.addLabel("security")
            nodes[0] = first
        }
        answers[7] = .to(.alerts, .http(status: 500, body: Data()))
        let adapter = makeAdapter(Stub(answers))

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.count == 14)
        #expect(updates.filter(\.isSecurity).map(\.number) == [458])
        #expect(await adapter.lastDiagnostics()?.securityAlertsReadable == false)
    }

    @Test("reports the rate limit that GitHub sent with the last answer")
    func rateLimitStatus() async throws {
        let adapter = makeAdapter(Stub([try Fixture.answer(empty)]))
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
        var answers = try fullRefresh()
        answers[6] = try Fixture.details { nodes in
            var first = nodes[0] as? [String: Any] ?? [:]
            first["url"] = "https://evil.example.com/openedx/api-doc-tools/pull/458"
            nodes[0] = first
            var second = nodes[1] as? [String: Any] ?? [:]
            second["url"] = "http://github.com/openedx/api-doc-tools/pull/457"
            nodes[1] = second
        }
        let adapter = makeAdapter(Stub(answers))

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.count == 12)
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
