import Foundation
import MaintenanceCore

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
        isDraft: Bool = false,
        ci: CIStatus = .passing,
        review: ReviewState = .reviewRequired
    ) -> UpdatePullRequest {
        let repository = repository(name)
        return UpdatePullRequest(
            id: PullRequestID(platform: .gitHub, repository: repository, number: number),
            repository: repository,
            number: number,
            title: "Bump example from 1.0.0 to 1.0.1",
            webURL: repository.webURL.appendingPathComponent("pull/\(number)"),
            author: "dependabot[bot]",
            createdAt: now,
            updatedAt: now,
            isDraft: isDraft,
            origin: .dependabot,
            updates: [PackageUpdate(ecosystem: "npm", name: "example", from: "1.0.0", to: "1.0.1")],
            updateType: .patch,
            isSecurity: false,
            ci: ci,
            review: review,
            mergeable: .clean,
            agent: nil
        )
    }
}
