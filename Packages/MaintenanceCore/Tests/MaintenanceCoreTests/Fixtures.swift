import Foundation
import MaintenanceCore
import Testing

enum Fixtures {
    static let now = Date(timeIntervalSince1970: 1_796_000_000)

    static func repository(_ name: String = "storefront") -> RepositoryRef {
        RepositoryRef(
            host: "github.com",
            owner: "acme",
            name: name,
            webURL: URL(fileURLWithPath: "/acme/\(name)")
        )
    }

    static func pullRequest(
        number: Int = 1,
        repository name: String = "storefront",
        hoursOld: Double = 0,
        isDraft: Bool = false,
        origin: Origin = .dependabot,
        packages: [String] = ["example"],
        isSecurity: Bool = false,
        ci: CIStatus = .passing,
        review: ReviewState = .reviewRequired,
        agent: AgentInfo? = nil
    ) -> UpdatePullRequest {
        let repository = repository(name)
        let createdAt = now.addingTimeInterval(-hoursOld * 3600)
        return UpdatePullRequest(
            id: PullRequestID(platform: .gitHub, repository: repository, number: number),
            repository: repository,
            number: number,
            title: "Bump example from 1.0.0 to 1.0.1",
            webURL: repository.webURL.appendingPathComponent("pull/\(number)"),
            author: "dependabot[bot]",
            createdAt: createdAt,
            updatedAt: createdAt,
            isDraft: isDraft,
            origin: origin,
            updates: packages.map { PackageUpdate(ecosystem: "npm", name: $0, from: "1.0.0", to: "1.0.1") },
            updateType: .patch,
            isSecurity: isSecurity,
            ci: ci,
            review: review,
            mergeable: .clean,
            agent: origin == .agent ? agent ?? AgentInfo() : nil
        )
    }

    static func snapshot(
        number: Int = 1,
        title: String = "Add dark mode",
        body: String = "",
        author: String = "mona",
        headBranch: String = "feature/dark-mode",
        labels: [String] = [],
        commitMessages: [String] = [],
        hasLinkedSecurityAlert: Bool = false,
        comments: [PullRequestComment] = []
    ) -> PullRequestSnapshot {
        let repository = repository()
        return PullRequestSnapshot(
            platform: .gitHub,
            repository: repository,
            number: number,
            title: title,
            body: body,
            webURL: repository.webURL.appendingPathComponent("pull/\(number)"),
            author: author,
            headBranch: headBranch,
            labels: labels,
            createdAt: now,
            updatedAt: now,
            commitMessages: commitMessages,
            hasLinkedSecurityAlert: hasLinkedSecurityAlert,
            comments: comments
        )
    }
}

/// A real pull request, recorded from a public repository. See `Fixtures/README.md`.
struct RecordedPullRequest: Decodable {
    let source: String
    let title: String
    let author: String
    let headBranch: String
    let labels: [String]
    let commitMessages: [String]
    let body: String

    static func load(_ name: String) throws -> RecordedPullRequest {
        let url = try #require(
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/PullRequests"),
            "Missing fixture \(name)"
        )
        return try JSONDecoder().decode(RecordedPullRequest.self, from: Data(contentsOf: url))
    }

    var snapshot: PullRequestSnapshot {
        Fixtures.snapshot(
            title: title,
            body: body,
            author: author,
            headBranch: headBranch,
            labels: labels,
            commitMessages: commitMessages
        )
    }
}
