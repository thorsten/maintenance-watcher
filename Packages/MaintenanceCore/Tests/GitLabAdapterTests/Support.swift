import Foundation
import MaintenanceCore
import Testing

@testable import GitLabAdapter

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
}

/// What every stub's token starts with. Tests look for it in errors.
let testToken = "t0ken"

/// A fixed point in time for the client's clock.
let recordingTime = Date(timeIntervalSince1970: 1_796_051_000)

func makeClient(
    _ stub: Stub,
    host: String = "gitlab.example.com",
    clock: TestClock = TestClock(recordingTime),
    maxConcurrentRequests: Int = 6,
    tokenProvider: TokenProvider? = nil
) -> GraphQLClient {
    let token = stub.token
    return GraphQLClient(
        host: host,
        tokenProvider: tokenProvider ?? { token },
        session: stub.session,
        maxConcurrentRequests: maxConcurrentRequests,
        now: { clock.now }
    )
}

/// The payload of the stubbed queries: an object with one string field.
struct Probe: Decodable, Sendable {
    var name: String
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
