import GitHubAdapter
import MaintenanceCore
import Testing

@Suite("GitHub adapter (M0 placeholder)")
struct GitHubAdapterTests {
    @Test("targets github.com by default and accepts another host")
    func host() {
        #expect(GitHubAdapter().platform == .gitHub)
        #expect(GitHubAdapter().host == "github.com")
        #expect(GitHubAdapter(host: "github.example.com").host == "github.example.com")
    }

    @Test("reports that it is not implemented instead of returning an empty list")
    func notImplemented() async {
        let adapter = GitHubAdapter()

        await #expect(throws: AdapterError.self) { try await adapter.checkAuth() }
        await #expect(throws: AdapterError.self) { try await adapter.listUpdatePullRequests(in: .default) }
    }
}
