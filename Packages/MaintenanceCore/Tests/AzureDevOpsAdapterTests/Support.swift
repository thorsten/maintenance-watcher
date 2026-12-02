import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

enum Fixture {
    static func data(_ name: String, extension fileExtension: String = "json") throws -> Data {
        let url = try #require(
            Bundle.module.url(forResource: name, withExtension: fileExtension, subdirectory: "Fixtures"),
            "Missing fixture \(name)"
        )
        return try Data(contentsOf: url)
    }
}

/// What every stub's token starts with. Tests look for it in errors.
let testToken = "t0ken"

/// A fixed point in time for the client's clock.
let recordingTime = Date(timeIntervalSince1970: 1_796_051_000)

func makeClient(
    _ stub: Stub,
    organization: String = "contoso",
    clock: TestClock = TestClock(recordingTime),
    maxConcurrentRequests: Int = 6,
    tokenProvider: TokenProvider? = nil
) -> RESTClient {
    let token = stub.token
    return RESTClient(
        organization: organization,
        tokenProvider: tokenProvider ?? { token },
        session: stub.session,
        maxConcurrentRequests: maxConcurrentRequests,
        now: { clock.now }
    )
}

/// An endpoint with the `api-version` the adapter uses.
func endpoint(_ path: String...) -> Endpoint {
    Endpoint(path: path, query: [URLQueryItem(name: "api-version", value: "7.1")])
}

/// The payload of the stubbed answers: an object with one string field.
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

/// The adapter's comment thread; Foundation has a `Thread` too.
typealias Thread = AzureDevOpsAdapter.Thread

/// Ids of the hand-written fixtures and of the policy types of the reference.
enum TestIDs {
    static let viewerID = "11111111-2222-3333-4444-555555555555"
    static let buildType = "0609b952-1397-4640-95ec-e00a01b2c241"
    static let countType = "fa4e907d-c16b-4a4c-9dfa-4906e5d171dd"
    static let requiredType = "fd2167ab-b0be-447a-8ec8-39368250530e"
}
