import MaintenanceCore
import Testing

/// Titles are the fallback when a pull request carries no structured data.
/// Every title below is a real one, seen on a public repository on 30 November 2026.
@Suite("Title parsing")
struct TitleParsingTests {
    struct Case: CustomTestStringConvertible, Sendable {
        var title: String
        var name: String?
        var from: String?
        var to: String?
        var type: UpdateType = .unknown
        var author = "dependabot[bot]"
        var testDescription: String { title }
    }

    static let dependabot: [Case] = [
        Case(
            title: "Bump Scalar.AspNetCore from 3.2.0 to 3.4.0", name: "Scalar.AspNetCore", from: "3.2.0", to: "3.4.0",
            type: .minor),
        Case(
            title: "build(deps): bump requests from 2.32.5 to 2.33.0", name: "requests", from: "2.32.5", to: "2.33.0",
            type: .minor),
        Case(
            title: "build: bump djangorestframework from 3.17.1 to 3.18.2", name: "djangorestframework", from: "3.17.1",
            to: "3.18.2", type: .minor),
        Case(
            title: "fix(deps): Bump web-push from 3.6.7 to 4.0.0", name: "web-push", from: "3.6.7", to: "4.0.0",
            type: .major),
        Case(
            title: "Build(deps-dev): bump @testing-library/jest-dom from 7.0.1 to 8.0.0 in /frontend",
            name: "@testing-library/jest-dom", from: "7.0.1", to: "8.0.0", type: .major
        ),
        Case(
            title: "Bump k8s.io/apimachinery from 0.27.3 to 0.37.3 in /internal/k8sconfig",
            name: "k8s.io/apimachinery", from: "0.27.3", to: "0.37.3", type: .minor
        ),
        Case(
            title: "Bump @tanstack/react-query from 5.108.2 to 5.108.4 in the dependencies group",
            name: "@tanstack/react-query", from: "5.108.2", to: "5.108.4", type: .patch
        ),
        Case(
            title: "chore(deps): bump symfony/phpunit-bridge from 6.4.51 to 8.1.10",
            name: "symfony/phpunit-bridge", from: "6.4.51", to: "8.1.10", type: .major
        ),
        Case(
            title: "build(deps): update tabulate requirement from >=0.9 to >=0.10.0",
            name: "tabulate", from: ">=0.9", to: ">=0.10.0", type: .minor
        ),
        Case(
            title: "Update google-api-python-client requirement from <3.0.0,>=2.196.0 to >=2.202.0,<3.0.0",
            name: "google-api-python-client", from: "<3.0.0,>=2.196.0", to: ">=2.202.0,<3.0.0", type: .minor
        ),
        // Grouped updates name no package in the title.
        Case(title: "Bump the nuget-minor group with 19 updates"),
        Case(title: "Bump the npm-minor-patch group across 10 directories with 8 updates"),
        Case(title: "deps(web): bump the web-minor-and-patch group in /web with 6 updates"),
        Case(title: "ci: bump the actions group with 6 updates"),
    ]

    static let renovate: [Case] = [
        Case(title: "chore(deps): update dependency etag to v2", name: "etag", to: "v2", author: "renovate[bot]"),
        Case(title: "Update dependency webpack to ~5.112.0", name: "webpack", to: "~5.112.0", author: "renovate[bot]"),
        Case(
            title: "build(deps): update dependency vite to v8.4.0 (main)", name: "vite", to: "v8.4.0",
            author: "renovate[bot]"),
        Case(
            title: "chore(deps): update postgres docker tag to v17.12", name: "postgres", to: "v17.12",
            author: "renovate[bot]"),
        Case(
            title: "chore(deps): update changesets/action action to v2", name: "changesets/action", to: "v2",
            author: "renovate[bot]"),
        Case(
            title: "chore(terraform): update provider cloudflare to v5", name: "cloudflare", to: "v5",
            author: "renovate[bot]"),
        Case(title: "chore(mise): update tool ruby to v4", name: "ruby", to: "v4", author: "renovate[bot]"),
        Case(
            title: "Update dependency @sentry/electron to v8", name: "@sentry/electron", to: "v8",
            author: "renovate[bot]"),
        Case(
            title: "chore(deps): update typescript-eslint monorepo to v8.74.0",
            name: "typescript-eslint", to: "v8.74.0", author: "renovate[bot]"
        ),
        Case(
            title: "Update node Docker digest to 3f1c9ab", name: "node", to: "3f1c9ab", type: .digest,
            author: "renovate[bot]"
        ),
        // Grouped or unnamed updates.
        Case(title: "chore(deps): update all non-major dependencies", author: "renovate[bot]"),
        Case(title: "chore(deps): update tanstack-router monorepo", author: "renovate[bot]"),
        Case(title: "chore(deps): update vite and rolldown (main)", author: "renovate[bot]"),
        Case(title: "fix(deps): update playground", author: "renovate[bot]"),
        Case(title: "Lock file maintenance", author: "renovate[bot]"),
    ]

    @Test("falls back to the title", arguments: dependabot + renovate)
    func titleFallback(_ testCase: Case) throws {
        let snapshot = Fixtures.snapshot(title: testCase.title, author: testCase.author, headBranch: "update")
        let pullRequest = try #require(PullRequestClassifier.classify(snapshot))

        #expect(pullRequest.title == testCase.title)
        #expect(pullRequest.updates.first?.name == testCase.name)
        #expect(pullRequest.updates.first?.from == testCase.from)
        #expect(pullRequest.updates.first?.to == testCase.to)
        #expect(pullRequest.updates.count == (testCase.name == nil ? 0 : 1))
        #expect(pullRequest.updateType == testCase.type)
    }

    static let hostile: [String] = [
        "",
        "   ",
        "Bump",
        "bump from to",
        "Update to",
        "Bump x from 1 to",
        String(repeating: "bump ", count: 5000),
        "Bump <script>alert(1)</script> from 1.0.0 to 2.0.0 in /a\n/b",
        "🚀 Bump 🚀 from 🚀 to 🚀",
        "Bump a from \u{0} to \u{202E}1.0.0",
        "chore(deps): " + String(repeating: "(", count: 2000),
    ]

    @Test("unparseable titles are still listed, with unknown values", arguments: hostile)
    func neverFails(_ title: String) throws {
        let snapshot = Fixtures.snapshot(title: title, body: title, labels: ["dependencies"], commitMessages: [title])
        let pullRequest = try #require(PullRequestClassifier.classify(snapshot))

        #expect(pullRequest.title == title)
        #expect(pullRequest.origin == .unknown)
    }
}
