import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

/// GitHub ends a search at a thousand results without saying that more exists.
@Suite("GitHub adapter: the search limit")
struct SearchLimitTests {
    /// A page of the light search with `count` pull requests by a person: none is a dependency update.
    private func plainPage(count: Int, hasNextPage: Bool, cursor: String) throws -> Stub.Answer {
        let nodes: [[String: Any]] = (0..<count).map { index in
            [
                "id": "PR_\(cursor)_\(index)", "title": "Fix a typo", "author": ["login": "alice"],
                "headRefName": "fix-\(index)", "isCrossRepository": false, "labels": ["nodes": [[String: Any]]()],
                "repository": ["name": "app", "isFork": false, "isArchived": false, "owner": ["login": "alpha"]],
            ]
        }
        let body: [String: Any] = [
            "data": [
                "search": ["pageInfo": ["hasNextPage": hasNextPage, "endCursor": cursor], "nodes": nodes]
            ]
        ]
        return .http(body: try JSONSerialization.data(withJSONObject: body))
    }

    @Test("a search that reaches GitHub's thousand results says that pull requests may be missing")
    func searchLimit() async throws {
        let pages = try (1...10).map { try plainPage(count: 100, hasNextPage: $0 < 10, cursor: "c\($0)") }
        let adapter = makeAdapter(
            Stub(pages), limits: GitHubAdapter.Limits(searchPageSize: 100, maxConcurrentRequests: 1))

        #expect(try await adapter.listUpdatePullRequests(in: Scope(owners: ["alpha"])).isEmpty)

        #expect(GitHubAdapter.searchResultLimit == 1000)
        #expect(await adapter.lastDiagnostics()?.fetchedPullRequests == 1000)
        #expect(
            await adapter.lastDiagnostics()?.partialErrors
                == ["A search reached GitHub's limit of 1000 results; pull requests beyond it were not read."])
    }

    @Test("a search below the limit says nothing")
    func belowSearchLimit() async throws {
        let pages = try (1...9).map { try plainPage(count: 100, hasNextPage: $0 < 9, cursor: "c\($0)") }
        let adapter = makeAdapter(
            Stub(pages), limits: GitHubAdapter.Limits(searchPageSize: 100, maxConcurrentRequests: 1))

        _ = try await adapter.listUpdatePullRequests(in: Scope(owners: ["alpha"]))

        #expect(await adapter.lastDiagnostics()?.partialErrors == [])
    }
}
