import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

// Dependabot has no service for Azure DevOps. Tools that run it in a pipeline open the pull request as the
// pipeline's or the token's user, on a branch that Dependabot names. The branch is what the core recognises.
@Suite("Azure DevOps adapter: pull requests of a Dependabot pipeline")
struct DependabotTests {
    private typealias Fake = FakeAzureDevOps
    private typealias Repo = FakeAzureDevOps.Repository
    private typealias Pull = FakeAzureDevOps.PullRequest

    private func updates(_ pull: Pull) async throws -> [UpdatePullRequest] {
        let fake = Fake([Repo("app", in: "Web", pullRequests: [pull])])
        return try await makeAdapter(fake.stub()).listUpdatePullRequests(in: .default)
    }

    @Test("a branch that starts with dependabot/ is a Dependabot update, whoever opened it and without a label")
    func branchIsEnough() async throws {
        let pull = Pull(
            id: 21, title: "Bump Newtonsoft.Json from 13.0.1 to 13.0.3", author: "Project Build Service",
            authorID: Fake.personID, branch: "dependabot/nuget/Newtonsoft.Json-13.0.3")

        let found = try await updates(pull)

        #expect(found.map(\.number) == [21])
        #expect(found.first?.origin == .dependabot)
        #expect(found.first?.updates.map(\.name) == ["Newtonsoft.Json"])
        #expect(found.first?.updates.first?.from == "13.0.1")
        #expect(found.first?.updates.first?.to == "13.0.3")
    }

    @Test("with another branch separator the pull request is found only by the label dependencies")
    func otherSeparator() async throws {
        let branch = "dependabot-nuget-Newtonsoft.Json-13.0.3"
        let title = "Bump Newtonsoft.Json from 13.0.1 to 13.0.3"
        let plain = Pull(id: 22, title: title, author: "Project Build Service", authorID: Fake.personID, branch: branch)
        var labelled = plain
        labelled.labels = ["dependencies"]

        #expect(try await updates(plain).isEmpty)
        #expect(try await updates(labelled).map(\.origin) == [.unknown])
    }
}
