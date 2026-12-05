import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

/// Anyone can open a pull request from a fork under a bot's branch name. Such a branch sets no origin.
@Suite("GitHub adapter: pull requests from forks")
struct ForkTests {
    /// The first recorded update, a Dependabot pull request on the branch `dependabot/uv/pytest-9.0.3`.
    private let number = 458
    private let stranger: [String: Any] = ["login": "mallory"]

    /// A full refresh in which the first update is a stranger's and has no label, in step one and in step
    /// two: a stranger cannot label a pull request.
    private func answers(fromFork: Bool?) throws -> [Stub.Answer] {
        var answers = try fullRefresh()
        answers[1] = try Fixture.candidatesPage(1) { nodes in
            nodes[0]["author"] = stranger
            nodes[0]["labels"] = ["nodes": [[String: Any]]()]
            nodes[0]["isCrossRepository"] = fromFork
        }
        answers[6] = try Fixture.details { nodes in
            guard var first = nodes[0] as? [String: Any] else { return }
            first["author"] = stranger
            first["labels"] = ["nodes": [[String: Any]]()]
            first["isCrossRepository"] = fromFork
            nodes[0] = first
        }
        return answers
    }

    @Test("a stranger's pull request from a fork is no update, whatever its branch is called", arguments: [true, nil])
    func branchFromFork(_ fromFork: Bool?) async throws {
        let stub = Stub(try answers(fromFork: fromFork))

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: .default)

        let first = try Fixture.updateIDs()[0]
        #expect(stub.detailRequests.first?.ids?.contains(first) == false)
        #expect(stub.detailRequests.first?.ids?.count == 13)
        #expect(!updates.contains { $0.number == number })
    }

    @Test("the same branch in the repository itself is Dependabot's")
    func branchInRepository() async throws {
        let stub = Stub(try answers(fromFork: false))

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: .default)

        #expect(stub.detailRequests.first?.ids?.count == 14)
        #expect(updates.first { $0.number == number }?.origin == .dependabot)
    }

    @Test("the details ask whether the branch is in a fork")
    func detailsAskForTheFork() {
        #expect(Queries.details.contains("isCrossRepository"))
    }
}
