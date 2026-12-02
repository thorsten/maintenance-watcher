import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

/// How the requests of one GitHub refresh grow (ADR 0013), counted by kind. The answers are built in code from
/// the recorded details node; the adapter runs with its default limits.
@Suite("GitHub adapter: requests of a refresh, by kind")
struct RequestCountTests {
    private struct Counts: Equatable {
        var viewer = 0
        var search = 0
        var details = 0
        var alerts = 0
        var other = 0
    }

    private struct Account {
        /// Repository name and number of every update, and how many other pull requests there are.
        var updates: [(repository: String, number: Int)]
        var others = 0
    }

    private func candidate(id: String, repository: String, title: String, author: String, branch: String) -> [String:
        Any]
    {
        [
            "id": id, "title": title, "author": ["login": author], "headRefName": branch,
            "labels": ["nodes": [Any]()],
            "repository": [
                "name": repository, "isFork": false, "isArchived": false, "owner": ["login": "octocat"],
            ] as [String: Any],
        ]
    }

    private func json(_ data: [String: Any]) throws -> Stub.Answer {
        .http(body: try JSONSerialization.data(withJSONObject: ["data": data]))
    }

    /// Every answer a refresh of this account can ask for.
    private func answers(for account: Account) throws -> [Stub.Answer] {
        var nodes: [[String: Any]] = []
        for (index, update) in account.updates.enumerated() {
            nodes.append(
                candidate(
                    id: "PR_update_\(index)", repository: update.repository,
                    title: "build(deps): bump pkg\(index) from 1.0.0 to 1.0.1", author: "dependabot",
                    branch: "dependabot/npm_and_yarn/pkg\(index)-1.0.1"))
        }
        for index in 0..<account.others {
            nodes.append(
                candidate(
                    id: "PR_other_\(index)", repository: "repo-0", title: "Add feature \(index)", author: "alice",
                    branch: "feature/\(index)"))
        }
        var result = [try Fixture.answer("viewer")]
        let pages = stride(from: 0, to: max(nodes.count, 1), by: 100).map {
            Array(nodes[$0..<min($0 + 100, nodes.count)])
        }
        for (index, page) in pages.enumerated() {
            let pageInfo: [String: Any] = ["hasNextPage": index < pages.count - 1, "endCursor": "cursor-\(index)"]
            result.append(try json(["search": ["pageInfo": pageInfo, "nodes": page] as [String: Any]]))
        }
        result += try detailsAnswers(for: account)
        result += try alertsAnswers(repositories: Set(account.updates.map(\.repository)).count)
        return result
    }

    private func detailsAnswers(for account: Account) throws -> [Stub.Answer] {
        let recorded = try #require(Fixture.object("details")["data"] as? [String: Any])
        let template = try #require((recorded["nodes"] as? [[String: Any]])?.first)
        return try stride(from: 0, to: account.updates.count, by: 25).map { start in
            var nodes: [[String: Any]] = []
            for index in start..<min(start + 25, account.updates.count) {
                let update = account.updates[index]
                var node = template
                node["number"] = update.number
                node["title"] = "build(deps): bump pkg\(index) from 1.0.0 to 1.0.1"
                node["headRefName"] = "dependabot/npm_and_yarn/pkg\(index)-1.0.1"
                node["url"] = "https://github.com/octocat/\(update.repository)/pull/\(update.number)"
                node["repository"] =
                    [
                        "name": update.repository, "url": "https://github.com/octocat/\(update.repository)",
                        "owner": ["login": "octocat"],
                    ] as [String: Any]
                nodes.append(node)
            }
            return try json(["nodes": nodes])
        }
    }

    private func alertsAnswers(repositories: Int) throws -> [Stub.Answer] {
        let rateLimit: [String: Any] = ["cost": 1, "limit": 5000, "remaining": 4900, "resetAt": "2026-11-30T16:34:01Z"]
        return try stride(from: 0, to: repositories, by: 25).map { start in
            var alerts: [String: Any] = ["rateLimit": rateLimit]
            for index in 0..<min(25, repositories - start) {
                alerts["r\(index)"] = ["vulnerabilityAlerts": ["nodes": [Any]()]]
            }
            return try json(alerts)
        }
    }

    private func count(_ account: Account) async throws -> (Counts, updates: Int) {
        let stub = Stub(try answers(for: account))
        let updates = try await makeAdapter(stub, limits: GitHubAdapter.Limits())
            .listUpdatePullRequests(in: Scope(owners: ["octocat"]))
        var counts = Counts()
        for request in stub.requests {
            switch Stub.Kind(query: request.query) {
            case .viewer: counts.viewer += 1
            case .candidates: counts.search += 1
            case .details: counts.details += 1
            case .alerts: counts.alerts += 1
            default: counts.other += 1
            }
        }
        return (counts, updates.count)
    }

    @Test("50 updates in 50 repositories of one owner: 1 search page, 2 details, 2 alerts (one per 25 repositories)")
    func fiftyRepositories() async throws {
        let account = Account(updates: (0..<50).map { ("repo-\($0)", 1) })

        let (counts, updates) = try await count(account)

        #expect(updates == 50)
        #expect(counts == Counts(viewer: 0, search: 1, details: 2, alerts: 2, other: 0))
    }

    @Test("the same 50 updates in 5 repositories: the same 1 search page and 2 details, only 1 alerts request")
    func fiveRepositories() async throws {
        let account = Account(updates: (0..<50).map { ("repo-\($0 % 5)", $0 + 1) })

        let (counts, updates) = try await count(account)

        #expect(updates == 50)
        #expect(counts == Counts(viewer: 0, search: 1, details: 2, alerts: 1, other: 0))
    }

    @Test("150 pull requests that are not updates add search pages (2 instead of 1) and no details or alerts")
    func otherPullRequests() async throws {
        let account = Account(updates: (0..<50).map { ("repo-\($0)", 1) }, others: 150)

        let (counts, updates) = try await count(account)

        #expect(updates == 50)
        #expect(counts == Counts(viewer: 0, search: 2, details: 2, alerts: 2, other: 0))
    }
}
