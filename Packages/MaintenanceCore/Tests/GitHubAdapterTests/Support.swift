import Foundation
import GitHubAdapter
import MaintenanceCore
import Testing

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

    /// A recorded search page, changed by `edit` before it is replayed.
    static func searchPage(_ number: Int, edit: (inout [[String: Any]]) -> Void) throws -> Stub.Answer {
        var root = try #require(try JSONSerialization.jsonObject(with: data("search-page-\(number)")) as? [String: Any])
        var payload = try #require(root["data"] as? [String: Any])
        var search = try #require(payload["search"] as? [String: Any])
        var nodes = try #require(search["nodes"] as? [[String: Any]])
        edit(&nodes)
        search["nodes"] = nodes
        payload["search"] = search
        root["data"] = payload
        return .http(body: try JSONSerialization.data(withJSONObject: root))
    }
}

/// What every stub's token starts with. Tests look for it in errors.
let testToken = "test-token-not-a-real-credential"

/// The time the fixtures were recorded, shortly before their rate limit window ends.
let recordingTime = Date(timeIntervalSince1970: 1_796_051_000)

/// Searches run one after the other by default, so that scripted answers arrive in a known order.
func makeAdapter(
    _ stub: Stub,
    host: String = "github.com",
    clock: TestClock = TestClock(recordingTime),
    pageSize: Int = 5,
    maxConcurrentSearches: Int = 1,
    tokenProvider: TokenProvider? = nil
) -> GitHubAdapter {
    let token = stub.token
    return GitHubAdapter(
        host: host,
        tokenProvider: tokenProvider ?? { token },
        session: stub.session,
        pageSize: pageSize,
        maxConcurrentSearches: maxConcurrentSearches,
        now: { clock.now }
    )
}

/// The answers of a complete default refresh: account, three pages for the account, nothing for the two
/// organisations, and the alerts of the three repositories that have updates.
func fullRefresh(alerts: String = "alerts-none") throws -> [Stub.Answer] {
    try [
        Fixture.answer("viewer"),
        Fixture.answer("search-page-1"),
        Fixture.answer("search-page-2"),
        Fixture.answer("search-page-3"),
        Fixture.answer("search-empty"),
        Fixture.answer("search-empty"),
        Fixture.answer(alerts),
    ]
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
