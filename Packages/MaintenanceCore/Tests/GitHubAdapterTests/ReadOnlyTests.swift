import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

/// The adapter is read-only by construction. These tests fail when that changes.
@Suite("GitHub adapter: read-only")
struct ReadOnlyTests {
    static let documents: [String] =
        [Queries.viewer, Queries.candidates, Queries.details, Queries.agentComments]
        + [1, 2, 25].map(Queries.securityAlerts(count:))

    @Test("every GraphQL document is a query", arguments: documents)
    func onlyQueries(_ document: String) {
        let words = Set(document.split { !$0.isLetter }.map { $0.lowercased() })

        #expect(document.hasPrefix("query "))
        #expect(!words.contains("mutation"))
        #expect(!words.contains("subscription"))
        // One operation per document.
        #expect(document.components(separatedBy: "query ").count == 2)
    }

    @Test("a full refresh sends nothing but GraphQL queries to the GraphQL endpoint")
    func requestsOfARefresh() async throws {
        let stub = Stub(try fullRefresh())

        _ = try await makeAdapter(stub).listUpdatePullRequests(in: .default)

        #expect(stub.requests.count == 8)
        for request in stub.requests {
            // GraphQL reads with POST; the path proves it is a GraphQL call and not a REST write.
            #expect(request.method == "POST")
            #expect(request.url.absoluteString == "https://api.github.com/graphql")
            #expect(ReadOnlyTests.documents.contains(request.query))
        }
    }

    @Test("repository names travel as variables, never inside the document")
    func alertsUseVariables() {
        let document = Queries.securityAlerts(count: 2)

        #expect(document.contains("repository(owner: $owner0, name: $name0)"))
        #expect(document.contains("repository(owner: $owner1, name: $name1)"))
        #expect(!document.contains("\""))
    }

    @Test("the recorded queries in docs/GITHUB-QUERIES.md are the ones the adapter sends")
    func documentedQueries() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let file = root.appendingPathComponent("docs/GITHUB-QUERIES.md")
        // The document is not part of the package; a checkout of the package alone has nothing to compare.
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }

        #expect(text.contains(Queries.viewer))
        #expect(text.contains(Queries.candidates))
        #expect(text.contains(Queries.details))
        #expect(text.contains(Queries.agentComments))
        #expect(text.contains(Queries.securityAlerts(count: 2)))
    }

    @Test("GitHub's enum values map onto the domain model")
    func enumMapping() {
        #expect(
            ["SUCCESS", "FAILURE", "ERROR", "PENDING", "EXPECTED", nil, "NEW"].map(Mapping.ciStatus) == [
                .passing, .failing, .failing, .pending, .pending, CIStatus.none, CIStatus.none,
            ])
        #expect(
            ["MERGEABLE", "CONFLICTING", "UNKNOWN", nil].map(Mapping.mergeable) == [
                .clean, .conflicting, .unknown, .unknown,
            ])
        #expect(Mapping.reviewState(viewerReview: "APPROVED", decision: "REVIEW_REQUIRED") == .approved)
        #expect(Mapping.reviewState(viewerReview: "CHANGES_REQUESTED", decision: "APPROVED") == .changesRequested)
        // Another reviewer's approval is not the owner's.
        #expect(Mapping.reviewState(viewerReview: nil, decision: "APPROVED") == ReviewState.none)
        #expect(Mapping.reviewState(viewerReview: "COMMENTED", decision: "REVIEW_REQUIRED") == .reviewRequired)
        #expect(Mapping.reviewState(viewerReview: "DISMISSED", decision: nil) == ReviewState.none)
    }
}
