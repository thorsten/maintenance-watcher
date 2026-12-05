import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

enum Fixture {
    static func data(_ name: String) throws -> Data {
        let url = try #require(
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
            "Missing fixture \(name)"
        )
        return try Data(contentsOf: url)
    }

    static func answer(_ name: String, status: Int = 200, headers: [String: String] = [:]) throws -> Stub.Answer {
        .http(status: status, headers: headers, body: try data(name))
    }

    /// A recorded page of the light search, with its pull requests changed by `edit` before it is replayed.
    static func candidatesPage(_ number: Int, edit: (inout [[String: Any]]) -> Void) throws -> Stub.Answer {
        var root = try object("candidates-page-\(number)")
        var payload = try #require(root["data"] as? [String: Any])
        var search = try #require(payload["search"] as? [String: Any])
        var nodes = try #require(search["nodes"] as? [[String: Any]])
        edit(&nodes)
        search["nodes"] = nodes
        payload["search"] = search
        root["data"] = payload
        return .http(body: try JSONSerialization.data(withJSONObject: root))
    }

    /// The recorded details answer, with its pull requests changed by `edit` before it is replayed.
    static func details(edit: (inout [Any]) -> Void) throws -> Stub.Answer {
        var root = try object("details")
        var payload = try #require(root["data"] as? [String: Any])
        var nodes = try #require(payload["nodes"] as? [Any])
        edit(&nodes)
        payload["nodes"] = nodes
        root["data"] = payload
        return .http(body: try JSONSerialization.data(withJSONObject: root))
    }

    static func object(_ name: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data(name)) as? [String: Any])
    }

    /// The ids of the fourteen dependency updates in the recorded pages, in the order of the search.
    static func updateIDs() throws -> [String] {
        try (1...3).flatMap { page -> [String] in
            let root = try object("candidates-page-\(page)")
            let search = (root["data"] as? [String: Any])?["search"] as? [String: Any]
            let nodes = search?["nodes"] as? [[String: Any]] ?? []
            return nodes.filter { ($0["author"] as? [String: Any])?["login"] as? String == "dependabot" }
                .compactMap { $0["id"] as? String }
        }
    }
}

/// What every stub's token starts with. Tests look for it in errors.
let testToken = "test-token-not-a-real-credential"

/// The time the fixtures were recorded, shortly before their rate limit window ends.
let recordingTime = Date(timeIntervalSince1970: 1_796_051_000)

/// Requests run one after the other by default, so that scripted answers arrive in a known order.
func makeAdapter(
    _ stub: Stub,
    host: String = "github.com",
    clock: TestClock = TestClock(recordingTime),
    limits: GitHubAdapter.Limits = GitHubAdapter.Limits(
        searchPageSize: 5, detailBatchSize: 25, maxConcurrentRequests: 1),
    tokenProvider: TokenProvider? = nil
) -> Refreshing {
    let token = stub.token
    return Refreshing(
        GitHubAdapter(
            host: host,
            tokenProvider: tokenProvider ?? { token },
            session: stub.session,
            limits: limits,
            now: { clock.now }
        )
    )
}

/// The answers of a complete default refresh: account, three pages for the account, nothing for the two
/// organisations, the details of the fourteen updates, and the alerts of the two repositories they are in.
func fullRefresh(alerts: String = "alerts-none") throws -> [Stub.Answer] {
    try [
        Fixture.answer("viewer"),
        Fixture.answer("candidates-page-1"),
        Fixture.answer("candidates-page-2"),
        Fixture.answer("candidates-page-3"),
        Fixture.answer("candidates-empty"),
        Fixture.answer("candidates-empty"),
        Fixture.answer("details"),
        Fixture.answer(alerts),
    ]
}

extension Stub.Request {
    var searchQuery: String? { variables["searchQuery"] as? String }
    var ids: [String]? { variables["ids"] as? [String] }
}

extension Stub {
    /// Details and alerts are requested at the same time, so tests find them by kind, not by position.
    var detailRequests: [Request] { requests.filter { $0.query == Queries.details } }
    var alertRequests: [Request] { requests.filter { Kind(query: $0.query) == .alerts } }
    var commentRequests: [Request] { requests.filter { $0.query == Queries.agentComments } }
}

func adapterError(_ body: () async throws -> some Sendable) async -> AdapterError? {
    do {
        _ = try await body()
        return nil
    } catch let error as AdapterError {
        return error
    } catch {
        Issue.record("Expected an AdapterError, got \(type(of: error))")
        return nil
    }
}

/// The adapter under test. It keeps the diagnostics of its last successful refresh for the assertions; the
/// adapter itself keeps nothing between refreshes.
actor Refreshing {
    let adapter: GitHubAdapter
    private var last: RefreshDiagnostics?

    init(_ adapter: GitHubAdapter) {
        self.adapter = adapter
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        let result = try await adapter.refresh(in: scope)
        last = result.diagnostics
        return result.updates
    }

    /// `nil` until a refresh succeeded.
    func lastDiagnostics() -> RefreshDiagnostics? { last }

    func checkAuth() async throws -> AccountInfo { try await adapter.checkAuth() }
    func discoverOwners() async throws -> [String] { try await adapter.discoverOwners() }
    func rateLimitStatus() async -> RateLimitStatus? { await adapter.rateLimitStatus() }
    func tokenScopes() async -> [String]? { await adapter.tokenScopes() }
}
