import MaintenanceCore
import Testing

/// Structured data first: Dependabot's commit metadata and Renovate's body table, from recorded pull requests.
@Suite("Parsing recorded pull requests")
struct RecordedPullRequestTests {
    struct Expected: CustomTestStringConvertible, Sendable {
        var fixture: String
        var origin: Origin
        var ecosystem: String?
        var count: Int
        /// The first package as `name from → to`.
        var first: String
        var type: UpdateType
        var testDescription: String { fixture }
    }

    static let dependabot: [Expected] = [
        Expected(
            fixture: "dependabot-api-doc-tools-455", origin: .dependabot, ecosystem: "uv", count: 1,
            first: "requests 2.32.5 → 2.33.0", type: .minor
        ),
        Expected(
            fixture: "dependabot-arxii-5362", origin: .dependabot, ecosystem: "npm", count: 1,
            first: "@testing-library/jest-dom 7.0.1 → 8.0.0", type: .major
        ),
        Expected(
            fixture: "dependabot-ebs-260", origin: .dependabot, ecosystem: "composer", count: 1,
            first: "symfony/phpunit-bridge 6.4.51 → 8.1.10", type: .major
        ),
        Expected(
            fixture: "dependabot-mobile-application-65", origin: .dependabot, ecosystem: "npm", count: 1,
            first: "@tanstack/react-query 5.108.2 → 5.108.4", type: .patch
        ),
        Expected(
            fixture: "dependabot-ticklog-4", origin: .dependabot, ecosystem: "pip", count: 1,
            first: "tabulate >=0.9 → >=0.10.0", type: .minor
        ),
        Expected(
            fixture: "dependabot-lodestar-10852", origin: .dependabot, ecosystem: "github-actions", count: 6,
            first: "github/codeql-action/init 4.39.4 → 4.39.5", type: .major
        ),
        Expected(
            fixture: "dependabot-helm-azure-tpl-119", origin: .dependabot, ecosystem: "go", count: 11,
            first: "github.com/aws/aws-sdk-go-v2 1.48.0 → 1.48.1", type: .minor
        ),
        Expected(
            fixture: "dependabot-kse-ai-notes-taker-75", origin: .dependabot, ecosystem: "npm", count: 6,
            first: "lucide-react 1.77.0 → 1.82.0", type: .minor
        ),
    ]

    static let renovate: [Expected] = [
        Expected(
            fixture: "renovate-vite-24254", origin: .renovate, ecosystem: "npm", count: 1,
            first: "etag ^1.8.1 → ^2.0.0", type: .major
        ),
        Expected(
            fixture: "renovate-base-8532", origin: .renovate, ecosystem: "npm", count: 1,
            first: "vite 8.3.8 → 8.4.0", type: .minor
        ),
        Expected(
            fixture: "renovate-backstage-37074", origin: .renovate, ecosystem: "npm", count: 1,
            first: "webpack ~5.111.0 → ~5.112.0", type: .minor
        ),
        Expected(
            fixture: "renovate-backstage-37153", origin: .renovate, ecosystem: nil, count: 1,
            first: "postgres 17.11 → 17.12", type: .minor
        ),
        Expected(
            fixture: "renovate-backstage-37161", origin: .renovate, ecosystem: nil, count: 1,
            first: "changesets/action v1.9.0 → v2.1.2", type: .major
        ),
        Expected(
            fixture: "renovate-immich-33631", origin: .renovate, ecosystem: nil, count: 1,
            first: "cloudflare 4.52.10 → 5.29.0", type: .major
        ),
        // Opened by a self-hosted Renovate account; recognised by its branch.
        Expected(
            fixture: "renovate-cilium-50184", origin: .renovate, ecosystem: nil, count: 1,
            first: "mfridman/protoc-gen-go-json v1.6.0 → v1.8.0", type: .minor
        ),
        Expected(
            fixture: "renovate-core-16408", origin: .renovate, ecosystem: "npm", count: 4,
            first: "@types/node ^26.6.6 → ^26.6.11", type: .minor
        ),
        Expected(
            fixture: "renovate-backstage-37155", origin: .renovate, ecosystem: "npm", count: 2,
            first: "@tanstack/history 1.131.2 → 1.162.5", type: .minor
        ),
        Expected(
            fixture: "renovate-cilium-50029", origin: .renovate, ecosystem: "pypi", count: 17,
            first: "PyYAML ==6.0.3 → ==6.0.4", type: .minor
        ),
    ]

    @Test("package, versions and update type are correct", arguments: dependabot + renovate)
    func parses(_ expected: Expected) throws {
        let recorded = try RecordedPullRequest.load(expected.fixture)
        let pullRequest = try #require(PullRequestClassifier.classify(recorded.snapshot))
        let first = try #require(pullRequest.updates.first)

        #expect(pullRequest.origin == expected.origin)
        #expect(pullRequest.updates.count == expected.count)
        #expect("\(first.name) \(first.from ?? "nil") → \(first.to ?? "nil")" == expected.first)
        #expect(first.ecosystem == expected.ecosystem)
        #expect(pullRequest.updateType == expected.type)
        #expect(pullRequest.updates.allSatisfy { $0.from != nil && $0.to != nil })
        #expect(Set(pullRequest.updates).count == pullRequest.updates.count)
        #expect(!pullRequest.isSecurity)
    }

    @Test("Dependabot: the body alone is enough when the commit messages are missing")
    func dependabotWithoutCommits() throws {
        var snapshot = try RecordedPullRequest.load("dependabot-lodestar-10852").snapshot
        snapshot.commitMessages = []
        let pullRequest = try #require(PullRequestClassifier.classify(snapshot))

        #expect(pullRequest.updates.count == 6)
        #expect(pullRequest.updates.last?.name == "amannn/action-semantic-pull-request")
        #expect(pullRequest.updateType == .major)
    }

    @Test("Dependabot: the metadata block alone gives names, target versions and the stated type")
    func dependabotMetadataOnly() throws {
        let message = """
            Bump things

            ---
            updated-dependencies:
            - dependency-name: "@scope/quoted"
              dependency-version: 2.0.0
              dependency-type: direct:production
              update-type: version-update:semver-major
            - dependency-name: plain
              dependency-version: 1.0.1
              dependency-type: indirect
              update-type: version-update:semver-patch
            ...

            Signed-off-by: dependabot[bot] <support@github.com>
            """
        let snapshot = Fixtures.snapshot(
            title: "Bump things", author: "dependabot[bot]", headBranch: "dependabot/bundler/things",
            commitMessages: [message]
        )
        let pullRequest = try #require(PullRequestClassifier.classify(snapshot))

        #expect(pullRequest.updates.map(\.name) == ["@scope/quoted", "plain"])
        #expect(pullRequest.updates.map(\.to) == ["2.0.0", "1.0.1"])
        #expect(pullRequest.updates.map(\.from) == [nil, nil])
        #expect(pullRequest.updates.map(\.ecosystem) == ["bundler", "bundler"])
        // No previous version to compare with: Dependabot's own statement decides.
        #expect(pullRequest.updateType == .major)
    }

    @Test("Dependabot: a Maven package is named differently in metadata and text")
    func dependabotMavenName() throws {
        let message = """
            Bump gson from 2.8.5 to 2.8.9

            Bumps [gson](https://github.com/google/gson) from 2.8.5 to 2.8.9.

            ---
            updated-dependencies:
            - dependency-name: com.google.code.gson:gson
              dependency-type: direct:production
            ...
            """
        let snapshot = Fixtures.snapshot(
            title: "Bump gson from 2.8.5 to 2.8.9", author: "dependabot", headBranch: "dependabot/maven/gson-2.8.9",
            commitMessages: [message]
        )
        let pullRequest = try #require(PullRequestClassifier.classify(snapshot))

        #expect(
            pullRequest.updates == [
                PackageUpdate(ecosystem: "maven", name: "com.google.code.gson:gson", from: "2.8.5", to: "2.8.9")
            ])
        #expect(pullRequest.updateType == .patch)
    }

    @Test("Renovate: a digest row and the stated update type")
    func renovateDigestTable() throws {
        let body = """
            This PR contains the following updates:

            | Package | Type | Update | Change |
            |---|---|---|---|
            | node | final | digest | `a81b2c4` → `3f1c9ab` |
            | [actions/cache](https://github.com/actions/cache) | action | pinDigest | → `0057852` |
            | [old-arrow](https://example.com) | | minor | `1.2.0` -> `1.3.0` |
            """
        let snapshot = Fixtures.snapshot(
            title: "Update all digests", body: body, author: "renovate[bot]", headBranch: "renovate/digests"
        )
        let pullRequest = try #require(PullRequestClassifier.classify(snapshot))

        #expect(pullRequest.updates.map(\.name) == ["node", "actions/cache", "old-arrow"])
        #expect(pullRequest.updates.map(\.from) == ["a81b2c4", nil, "1.2.0"])
        #expect(pullRequest.updates.map(\.to) == ["3f1c9ab", "0057852", "1.3.0"])
        #expect(pullRequest.updateType == .minor)
    }

    @Test("an agent pull request is parsed when its body follows a bot's format")
    func agentBody() throws {
        let body = """
            Prepared by the maintenance agent.

            | Package | From | To |
            | --- | --- | --- |
            | [symfony/http-kernel](https://github.com/symfony/http-kernel) | `7.3.1` | `7.3.4` |
            | twig/twig | `3.21.0` | `3.22.0` |
            """
        let snapshot = Fixtures.snapshot(title: "Weekly maintenance", body: body, headBranch: "maintenance/week-48")
        let pullRequest = try #require(PullRequestClassifier.classify(snapshot))

        #expect(pullRequest.origin == .agent)
        #expect(pullRequest.agent != nil)
        #expect(pullRequest.updates.map(\.name) == ["symfony/http-kernel", "twig/twig"])
        #expect(pullRequest.updateType == .minor)
    }
}
