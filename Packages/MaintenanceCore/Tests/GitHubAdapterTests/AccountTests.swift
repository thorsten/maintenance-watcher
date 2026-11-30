import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

@Suite("GitHub adapter: account")
struct AccountTests {
    @Test("discovers the owners: the account first, then its organisations")
    func discoverOwners() async throws {
        let stub = Stub([try Fixture.answer("viewer")])

        #expect(try await makeAdapter(stub).discoverOwners() == ["octocat", "acme", "widgets-inc"])
        #expect(stub.requests.map(\.query) == [Queries.viewer])
    }

    @Test("reports the token's scopes and whether they allow a write")
    func tokenScopes() async throws {
        let stub = Stub([try Fixture.answer("viewer", headers: ["X-OAuth-Scopes": "read:org, repo , gist"])])
        let adapter = makeAdapter(stub)
        #expect(await adapter.tokenScopes() == nil)

        _ = try await adapter.checkAuth()

        #expect(await adapter.tokenScopes() == ["read:org", "repo", "gist"])
        #expect(TokenScopes.canWrite(["read:org", "repo"]) == true)
        #expect(TokenScopes.canWrite(["read:org", "repo:status", "security_events"]) == false)
        #expect(TokenScopes.canWrite([]) == false)
        #expect(TokenScopes.canWrite(nil) == nil)
    }
}
