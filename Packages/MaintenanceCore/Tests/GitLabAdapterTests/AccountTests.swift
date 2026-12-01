import Foundation
import MaintenanceCore
import Testing

@testable import GitLabAdapter

@Suite("GitLab adapter: account")
struct AccountTests {
    @Test("checkAuth reports the account's user name and display name")
    func checkAuth() async throws {
        let stub = FakeGitLab([]).stub()

        let account = try await makeAdapter(stub).checkAuth()

        #expect(account == AccountInfo(login: "alice", displayName: "Alice Example"))
        let request = try #require(stub.requests.first)
        #expect(stub.requests.count == 1)
        #expect(request.query == Queries.currentUser)
        #expect(request.url.absoluteString == "https://gitlab.example.com/api/graphql")
        #expect(request.authorization == "Bearer \(stub.token)")
    }

    @Test("checkAuth reads the recorded answer")
    func recordedAccount() async throws {
        let stub = Stub([try Fixture.answer("current-user")])

        #expect(
            try await makeAdapter(stub).checkAuth() == AccountInfo(login: "watch-owner", displayName: "Watch Owner"))
    }

    @Test("a token GitLab does not accept: currentUser is null, which is an auth error")
    func unknownAccount() async {
        let gitlab = FakeGitLab([])
        gitlab.user = nil

        #expect(await adapterError { try await makeAdapter(gitlab.stub()).checkAuth() } == .auth)
        #expect(await adapterError { try await makeAdapter(gitlab.stub()).discoverOwners() } == .auth)
    }

    @Test("discovers the owners: the account first when it has projects, then the rest sorted, each once")
    func discoverOwners() async throws {
        let stub = FakeGitLab(
            ["zeta/app", "platform/tools/cli", "alice/dotfiles", "Beta/web", "platform/api"].map {
                FakeGitLab.Project(path: $0)
            }
        ).stub()

        let owners = try await makeAdapter(stub).discoverOwners()

        #expect(owners == ["alice", "Beta", "platform", "zeta"])
        // All pages of projects, and no merge request.
        #expect(stub.projectRequests.count == 3)
        #expect(stub.mergeRequestRequests.isEmpty)
    }

    @Test("an account without projects of its own is not among the owners")
    func ownersWithoutOwnProjects() async throws {
        let stub = FakeGitLab([FakeGitLab.Project(path: "platform/api")]).stub()

        #expect(try await makeAdapter(stub).discoverOwners() == ["platform"])
    }
}
