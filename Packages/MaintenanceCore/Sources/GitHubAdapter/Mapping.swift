import Foundation
import MaintenanceCore

/// Maps GitHub's data onto the platform-neutral snapshot. No interpretation happens here beyond
/// translating GitHub's enum values.
enum Mapping {
    /// Returns `nil` when the node points anywhere but to an `https` address on the configured host.
    static func snapshot(from node: PullRequestNode, host: String) -> PullRequestSnapshot? {
        guard isOnHost(node.url, host: host), isOnHost(node.repository.url, host: host) else { return nil }
        let repository = RepositoryRef(
            host: host,
            owner: node.repository.owner.login,
            name: node.repository.name,
            webURL: node.repository.url
        )
        return PullRequestSnapshot(
            platform: .gitHub,
            repository: repository,
            number: node.number,
            title: node.title,
            body: node.body ?? "",
            webURL: node.url,
            // A deleted account has no author.
            author: node.author?.login ?? "",
            headBranch: node.headRefName,
            // Without the answer it counts as a fork: a branch name then proves nothing.
            isFromFork: node.isCrossRepository != false,
            labels: (node.labels?.nodes ?? []).compactMap { $0?.name },
            createdAt: node.createdAt,
            updatedAt: node.updatedAt,
            isDraft: node.isDraft,
            ci: ciStatus(node.statusCheckRollup?.state),
            review: reviewState(viewerReview: node.viewerLatestReview?.state, decision: node.reviewDecision),
            mergeable: mergeable(node.mergeable),
            commitMessages: (node.commits?.nodes ?? []).compactMap { $0?.commit.message }
        )
    }

    static func isOnHost(_ url: URL, host: String) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.lowercased() == host.lowercased()
    }

    /// `StatusState`: EXPECTED, ERROR, FAILURE, PENDING, SUCCESS.
    static func ciStatus(_ state: String?) -> CIStatus {
        switch state {
        case "SUCCESS": .passing
        case "FAILURE", "ERROR": .failing
        case "PENDING", "EXPECTED": .pending
        default: .none
        }
    }

    /// The owner's own review decides. Without one, GitHub's review decision says whether a review is required.
    static func reviewState(viewerReview: String?, decision: String?) -> ReviewState {
        switch viewerReview {
        case "APPROVED": return .approved
        case "CHANGES_REQUESTED": return .changesRequested
        default: break
        }
        return decision == "REVIEW_REQUIRED" ? .reviewRequired : .none
    }

    /// `MergeableState`: MERGEABLE, CONFLICTING, UNKNOWN.
    static func mergeable(_ state: String?) -> Mergeable {
        switch state {
        case "MERGEABLE": .clean
        case "CONFLICTING": .conflicting
        default: .unknown
        }
    }

    /// Owner and repository names become part of a search string, so only GitHub's own alphabet is let through.
    static func isValidOwner(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 100
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    static func isValidRepositoryName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 100
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }
    }
}
