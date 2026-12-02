import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

// The end of a project's pull request paging: what counts as the last page.
@Suite("Azure DevOps adapter: end of paging")
struct PagingTests {
    private typealias Fake = FakeAzureDevOps
    private typealias Repo = FakeAzureDevOps.Repository
    private typealias Pull = FakeAzureDevOps.PullRequest

    private let limits = AzureDevOpsAdapter.Limits(
        pullRequestPageSize: 2, maxPagesPerProject: 4, maxConcurrentRequests: 1)

    private func listPages(_ stub: Stub) -> [String?] {
        stub.requests.filter { $0.kind.hasPrefix("list:") }.map { $0.query("$skip") }
    }

    @Test("a full page of malformed entries does not end the paging; the next page is read")
    func malformedFullPage() async throws {
        let repository = Repo("app", in: "Web", pullRequests: [Pull(id: 7)])
        let fake = Fake([repository])
        fake.intercept = { request in
            guard request.kind.hasPrefix("list:") else { return nil }
            let items: [[String: Any]]
            switch request.query("$skip") {
            case "0": items = [["junk": true], ["junk": false]]
            case "2": items = [Fake.json(Pull(id: 7), in: repository)]
            default: items = []
            }
            return .http(body: (try? JSONSerialization.data(withJSONObject: ["value": items])) ?? Data())
        }
        let stub = fake.stub()
        let adapter = makeAdapter(stub, limits: limits)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number) == [7])
        #expect(listPages(stub) == ["0", "2"])
        #expect(try #require(await adapter.refreshDiagnostics()).skippedPullRequests == 2)
    }

    @Test(
        "the last allowed page is the real last page: no partial error",
        arguments: [7, 6])  // a short last page, and an empty one
    func lastAllowedPageIsLast(count: Int) async throws {
        let stub = Fake([Repo("app", in: "Web", pullRequests: (1...count).map { Pull(id: $0) })]).stub()
        let adapter = makeAdapter(stub, limits: limits)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.count == count)
        #expect(listPages(stub) == ["0", "2", "4", "6"])
        #expect(try #require(await adapter.refreshDiagnostics()).partialErrors.isEmpty)
    }

    @Test("full pages up to the bound: more may exist, so the project is named")
    func fullPagesToTheBound() async throws {
        let stub = Fake([Repo("app", in: "Web", pullRequests: (1...9).map { Pull(id: $0) })]).stub()
        let adapter = makeAdapter(stub, limits: limits)

        _ = try await adapter.listUpdatePullRequests(in: .default)

        #expect(listPages(stub) == ["0", "2", "4", "6"])
        let errors = try #require(await adapter.refreshDiagnostics()).partialErrors
        #expect(errors.count == 1)
        #expect(errors.first?.contains("Web") == true)
    }
}
