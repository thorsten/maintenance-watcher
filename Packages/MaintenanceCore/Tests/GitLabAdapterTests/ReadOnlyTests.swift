import Foundation
import Testing

@testable import GitLabAdapter

/// The adapter is read-only by construction. These tests fail when that changes.
@Suite("GitLab adapter: read-only")
struct ReadOnlyTests {
    static let documents: [String] =
        [Queries.currentUser, Queries.projects, Queries.notes]
        + [1, 2, Queries.projectsPerDocument].map(Queries.mergeRequests(count:))

    @Test("every GraphQL document is a query", arguments: documents)
    func onlyQueries(_ document: String) {
        let words = Set(document.split { !$0.isLetter }.map { $0.lowercased() })

        #expect(document.hasPrefix("query "))
        #expect(!words.contains("mutation"))
        #expect(!words.contains("subscription"))
        // One operation per document.
        #expect(document.components(separatedBy: "query ").count == 2)
    }

    @Test("project paths and iids travel as variables, never inside the document")
    func pathsAreVariables() {
        let document = Queries.mergeRequests(count: 2)

        #expect(document.contains("p0: project(fullPath: $path0)"))
        #expect(document.contains("p1: project(fullPath: $path1)"))
        #expect(document.contains("$path1: ID!"))
        #expect(document.contains("after: $after1"))
        #expect(!document.contains("\""))
        #expect(Queries.notes.contains("project(fullPath: $path)"))
        #expect(Queries.notes.contains("mergeRequests(iids: $iids"))
        #expect(!Queries.notes.contains("\""))
    }

    @Test("the recorded queries in docs/GITLAB-QUERIES.md are the ones the adapter sends")
    func documentedQueries() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let file = root.appendingPathComponent("docs/GITLAB-QUERIES.md")
        // The document is not part of the package; a checkout of the package alone has nothing to compare.
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }

        #expect(text.contains(Queries.currentUser))
        #expect(text.contains(Queries.projects))
        #expect(text.contains(Queries.mergeRequests(count: 2)))
        #expect(text.contains(Queries.notes))
    }
}
