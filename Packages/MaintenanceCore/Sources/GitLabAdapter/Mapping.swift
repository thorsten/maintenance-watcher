import Foundation
import MaintenanceCore

/// Maps GitLab's data onto the platform-neutral snapshot. No interpretation happens here beyond translating
/// GitLab's enum values.
enum Mapping {
    /// Returns `nil` when the merge request or its project points anywhere but to an `https` address on the
    /// configured host, or when its `iid` is not a positive integer. `viewer` is the account's user name.
    static func snapshot(
        from node: MergeRequestNode, project: ProjectNode, host: String, viewer: String
    ) -> PullRequestSnapshot? {
        guard let webURL = onHost(node.webUrl, host: host),
            let projectURL = onHost(project.webUrl, host: host),
            let number = positiveInteger(node.iid),
            let path = split(fullPath: project.fullPath)
        else { return nil }
        let reviewers = (node.reviewers?.nodes ?? []).compactMap { $0 }
        let reviewerStates = Dictionary(
            reviewers.compactMap { reviewer in
                reviewer.mergeRequestInteraction?.reviewState.map { (reviewer.username, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
        return PullRequestSnapshot(
            platform: .gitLab,
            repository: RepositoryRef(host: host, owner: path.owner, name: path.name, webURL: projectURL),
            number: number,
            title: node.title,
            body: node.description ?? "",
            webURL: webURL,
            // A deleted account has no author.
            author: node.author?.username ?? "",
            headBranch: node.sourceBranch,
            isFromFork: isFromFork(node),
            labels: (node.labels?.nodes ?? []).compactMap { $0?.title },
            createdAt: node.createdAt,
            updatedAt: node.updatedAt,
            isDraft: node.draft,
            ci: ciStatus(node.headPipeline?.status),
            review: reviewState(
                viewer: viewer,
                approvedBy: (node.approvedBy?.nodes ?? []).compactMap { $0?.username },
                reviewerStates: reviewerStates,
                approved: node.approved
            ),
            mergeable: mergeable(conflicts: node.conflicts, detailedStatus: node.detailedMergeStatus),
            // Only the Dependabot parser reads commit messages; GitLab has no Dependabot.
            commitMessages: [],
            hasLinkedSecurityAlert: false
        )
    }

    /// True unless the source branch is in the project itself. Without the source project it counts as a fork.
    static func isFromFork(_ node: MergeRequestNode) -> Bool {
        guard let source = node.sourceProjectId else { return true }
        return source != node.targetProjectId
    }

    /// The link, when it is an `https` address on the configured host.
    private static func onHost(_ link: String?, host: String) -> URL? {
        guard let link, let url = URL(string: link), url.scheme?.lowercased() == "https",
            url.host?.lowercased() == host.lowercased()
        else { return nil }
        return url
    }

    private static func positiveInteger(_ text: String) -> Int? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(text), value > 0
        else { return nil }
        return value
    }

    /// `PipelineStatusEnum`. Canceled and skipped pipelines say nothing about the change: none.
    static func ciStatus(_ status: String?) -> CIStatus {
        switch status {
        case "SUCCESS": .passing
        case "FAILED": .failing
        case "CREATED", "WAITING_FOR_RESOURCE", "PREPARING", "WAITING_FOR_CALLBACK", "PENDING", "RUNNING", "MANUAL",
            "SCHEDULED", "CANCELING":
            .pending
        default: .none
        }
    }

    /// In this order: the account approved; the account requested changes as a reviewer; `approved` is false;
    /// otherwise none. User names are compared without case. `approved` is false while required approvals are
    /// missing where approval rules apply (Enterprise Edition), but on Community Edition and without the approval
    /// feature only while nobody at all has approved (ADR 0022). The counter does not depend on it.
    static func reviewState(
        viewer: String, approvedBy: [String], reviewerStates: [String: String], approved: Bool?
    ) -> ReviewState {
        let account = viewer.lowercased()
        if !account.isEmpty {
            if approvedBy.contains(where: { $0.lowercased() == account }) { return .approved }
            let ownState = reviewerStates.first { $0.key.lowercased() == account }?.value
            if ownState == "REQUESTED_CHANGES" { return .changesRequested }
        }
        return approved == false ? .reviewRequired : .none
    }

    /// `conflicts` answers from GitLab's last check; while a check is pending the answer is unknown.
    static func mergeable(conflicts: Bool?, detailedStatus: String?) -> Mergeable {
        switch conflicts {
        case true: return .conflicting
        case false:
            let checking: Set<String> = ["CHECKING", "UNCHECKED", "PREPARING"]
            return detailedStatus.map(checking.contains) == true ? .unknown : .clean
        case nil: return .unknown
        }
    }

    /// The notes as comments, without the ones GitLab writes itself.
    static func comments(from notes: [NoteNode]) -> [PullRequestComment] {
        notes.filter { !$0.system }.map {
            // A deleted account has no author; such a note can never be the agent's.
            PullRequestComment(author: $0.author?.username ?? "", body: $0.body ?? "", updatedAt: $0.updatedAt)
        }
    }

    /// A full project or namespace path: parts of letters, digits, `-`, `_`, `.`, joined by `/`; no empty
    /// part, no part that is `.` or `..`, at most 255 characters. Paths become GraphQL variables, never text.
    static func isValidPath(_ path: String) -> Bool {
        guard !path.isEmpty, path.count <= 255 else { return false }
        return path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { part in
            !part.isEmpty && part != "." && part != ".."
                && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }
        }
    }

    /// "group/sub/project" -> (owner: "group/sub", name: "project"); nil without a slash.
    static func split(fullPath: String) -> (owner: String, name: String)? {
        guard let slash = fullPath.lastIndex(of: "/") else { return nil }
        let owner = String(fullPath[..<slash])
        let name = String(fullPath[fullPath.index(after: slash)...])
        guard !owner.isEmpty, !name.isEmpty else { return nil }
        return (owner, name)
    }
}
