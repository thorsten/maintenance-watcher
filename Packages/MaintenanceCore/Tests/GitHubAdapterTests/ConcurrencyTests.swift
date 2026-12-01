import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

@Suite("GitHub adapter: requests in flight")
struct ConcurrencyTests {
    private let ownScope = Scope(owners: ["octocat"])

    @Test("never more requests in flight than the limit, although details and alerts are read at the same time")
    func concurrencyLimit() async throws {
        // One details request per update, two at a time; the alerts are read meanwhile.
        var answers = try [1, 2, 3].map { try Fixture.answer("candidates-page-\($0)") }
        answers += try (0..<14).map { _ in try Fixture.answer("details") }
        answers.append(try Fixture.answer("alerts-none"))
        let stub = Stub(answers, delay: 0.02)
        let limits = GitHubAdapter.Limits(searchPageSize: 5, detailBatchSize: 1, maxConcurrentRequests: 2)

        _ = try await makeAdapter(stub, limits: limits).listUpdatePullRequests(in: ownScope)

        #expect(stub.detailRequests.count == 14)
        #expect(stub.alertRequests.count == 1)
        #expect(stub.maxActive == 2)
    }
}
