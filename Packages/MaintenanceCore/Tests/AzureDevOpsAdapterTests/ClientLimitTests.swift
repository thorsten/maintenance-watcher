import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

@Suite("Azure DevOps client: bounded waits and typed failures")
struct ClientLimitTests {
    @Test("a reported reset is never further ahead than an hour", arguments: ["1e300", "99999999999"])
    func rateLimitResetIsCapped(_ header: String) async throws {
        let headers = ["X-RateLimit-Limit": "200", "X-RateLimit-Remaining": "40", "X-RateLimit-Reset": header]
        let client = makeClient(Stub([.http(headers: headers, body: Data(#"{"name":"x"}"#.utf8))]))

        _ = try await client.get(endpoint("_apis"), as: Probe.self)

        #expect(
            await client.rateLimit()
                == RateLimitStatus(limit: 200, remaining: 40, resetAt: recordingTime.addingTimeInterval(3600)))
    }

    @Test("a caller that tolerates a missing resource gets the 404 as an error of its own, with what to report")
    func notFoundForACallerThatAsks() async throws {
        let client = makeClient(Stub([.http(status: 404, body: Data("page".utf8))]))

        let error = await #expect(throws: RESTClient.NotFoundError.self) {
            _ = try await client.get(endpoint("_apis", "projects"), as: Probe.self, readsForbidden: true)
        }

        guard case .unexpected(let text)? = error?.reported else {
            Issue.record("Expected unexpected, got \(String(describing: error?.reported))")
            return
        }
        #expect(text.contains("contoso") && text.contains("not found"))
    }
}
