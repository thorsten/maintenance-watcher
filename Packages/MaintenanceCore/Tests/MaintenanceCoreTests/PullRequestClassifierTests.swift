import MaintenanceCore
import Testing

@Suite("Classifying a fetched list")
struct PullRequestClassifierTests {
    @Test("a normal feature pull request is never shown")
    func featurePullRequest() {
        #expect(PullRequestClassifier.classify(Fixtures.snapshot()) == nil)
        #expect(PullRequestClassifier.classify(Fixtures.snapshot(title: "Bump version from 1.0.0 to 1.1.0")) == nil)
    }

    @Test("keeps only dependency updates, in the given order")
    func filtersList() {
        let snapshots = [
            Fixtures.snapshot(number: 1, author: "dependabot[bot]"),
            Fixtures.snapshot(number: 2),
            Fixtures.snapshot(number: 3, headBranch: "renovate/x"),
            Fixtures.snapshot(number: 4, labels: ["maintenance-agent"]),
        ]

        let list = PullRequestClassifier.classify(snapshots)

        #expect(list.map(\.number) == [1, 3, 4])
        #expect(list.map(\.origin) == [.dependabot, .renovate, .agent])
        #expect(list.map { $0.agent != nil } == [false, false, true])
    }

    @Test("copies the state the adapter read")
    func copiesState() throws {
        var snapshot = Fixtures.snapshot(number: 7, author: "dependabot[bot]")
        snapshot.isDraft = true
        snapshot.ci = .failing
        snapshot.review = .approved
        snapshot.mergeable = .conflicting

        let pullRequest = try #require(PullRequestClassifier.classify(snapshot))

        #expect(pullRequest.id == PullRequestID(platform: .gitHub, repository: snapshot.repository, number: 7))
        #expect(pullRequest.isDraft)
        #expect(pullRequest.ci == .failing)
        #expect(pullRequest.review == .approved)
        #expect(pullRequest.mergeable == .conflicting)
        #expect(pullRequest.webURL == snapshot.webURL)
        #expect(pullRequest.createdAt == snapshot.createdAt)
    }

    @Test("security: label, linked alert or Renovate's marker")
    func security() throws {
        func isSecurity(_ snapshot: PullRequestSnapshot) throws -> Bool {
            try #require(PullRequestClassifier.classify(snapshot)).isSecurity
        }

        #expect(try !isSecurity(Fixtures.snapshot(author: "dependabot[bot]")))
        #expect(try isSecurity(Fixtures.snapshot(author: "dependabot[bot]", labels: ["dependencies", "Security"])))
        #expect(try isSecurity(Fixtures.snapshot(author: "dependabot[bot]", hasLinkedSecurityAlert: true)))
        #expect(
            try isSecurity(
                Fixtures.snapshot(title: "Update dependency lodash to v4.17.21 [SECURITY]", author: "renovate[bot]")
            )
        )
        // The marker is Renovate's. In another author's title it is only text.
        #expect(try !isSecurity(Fixtures.snapshot(title: "Bump x from 1 to 2 [SECURITY]", author: "dependabot[bot]")))
    }

    @Test("Renovate's security marker does not disturb title parsing")
    func securityMarkerInTitle() throws {
        let snapshot = Fixtures.snapshot(
            title: "Update dependency lodash to v4.17.21 [SECURITY]", author: "renovate[bot]")
        let pullRequest = try #require(PullRequestClassifier.classify(snapshot))

        #expect(pullRequest.updates == [PackageUpdate(ecosystem: nil, name: "lodash", from: nil, to: "v4.17.21")])
    }
}
