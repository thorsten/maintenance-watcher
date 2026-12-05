import Foundation
import MaintenanceCore

/// Maps Azure DevOps' data onto the platform-neutral snapshot. No interpretation happens here beyond
/// translating Azure DevOps' values.
enum Mapping {
    private static let refPrefix = "refs/heads/"

    static func headBranch(_ ref: String?) -> String {
        guard let ref else { return "" }
        return ref.hasPrefix(refPrefix) ? String(ref.dropFirst(refPrefix.count)) : ref
    }

    /// `PullRequestAsyncStatus`. Only a finished check says anything.
    static func mergeable(_ status: String?) -> Mergeable {
        switch status {
        case "conflicts": .conflicting
        case "succeeded": .clean
        default: .unknown
        }
    }

    // MARK: Policies

    private static func records(of types: Set<String>, in records: [PolicyEvaluation]) -> [String] {
        records.compactMap { record in
            guard let typeID = record.typeID?.lowercased(), types.contains(typeID) else { return nil }
            return record.status
        }
    }

    /// From the build and status records, in this order: a rejected or broken one fails; a queued or running
    /// one is pending; an approved one passes; anything else says nothing.
    static func ci(_ records: [PolicyEvaluation]) -> CIStatus {
        let statuses = Self.records(of: PolicyTypes.build.union(PolicyTypes.status), in: records)
        if statuses.contains(where: { $0 == "rejected" || $0 == "broken" }) { return .failing }
        if statuses.contains(where: { $0 == "queued" || $0 == "running" }) { return .pending }
        return statuses.contains("approved") ? .passing : .none
    }

    /// In this order: my vote approves; my vote asks for changes; a reviewer policy waits or fails; otherwise
    /// none. Ids are compared without case.
    static func review(reviewers: [Reviewer], me viewer: String, records: [PolicyEvaluation]) -> ReviewState {
        let account = viewer.lowercased()
        if !account.isEmpty, let vote = reviewers.first(where: { $0.id?.lowercased() == account })?.vote {
            if vote == 10 || vote == 5 { return .approved }
            if vote == -5 || vote == -10 { return .changesRequested }
        }
        let waiting: Set<String> = ["queued", "running", "rejected", "broken"]
        let statuses = Self.records(of: PolicyTypes.reviewers, in: records)
        return statuses.contains(where: waiting.contains) ? .reviewRequired : .none
    }

    // MARK: Links

    /// Unreserved characters stay; everything else, `/` included, is percent-encoded.
    private static let unreserved = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~".utf8)

    private static func encode(_ text: String) -> String {
        text.utf8.map { unreserved.contains($0) ? String(UnicodeScalar($0)) : String(format: "%%%02X", $0) }.joined()
    }

    private static func url(_ segments: [String]) -> URL? {
        guard segments.allSatisfy({ !$0.isEmpty }) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = RESTClient.host
        components.percentEncodedPath = segments.map { "/" + encode($0) }.joined()
        return components.url
    }

    static func webURL(organization: String, project: String, repository: String, id: Int) -> URL? {
        guard RESTClient.isValidOrganization(organization) else { return nil }
        return url([organization, project, "_git", repository, "pullrequest", String(id)])
    }

    /// `owner` is `<organisation>/<project>`. A repository without a project is skipped. A `webUrl` must be an
    /// `https` address on `dev.azure.com` whose first path segment is the organisation. UNCONFIRMED (assumption
    /// 4): the list may not carry `webUrl`; then the address is built from the organisation, project and name.
    static func repositoryRef(_ repository: Repository, organization: String) -> RepositoryRef? {
        guard RESTClient.isValidOrganization(organization), let project = repository.project, !project.name.isEmpty,
            !repository.name.isEmpty
        else { return nil }
        let link: URL?
        if let webUrl = repository.webUrl {
            link = onOrganization(webUrl, organization: organization)
        } else {
            link = url([organization, project.name, "_git", repository.name])
        }
        guard let link else { return nil }
        return RepositoryRef(
            host: RESTClient.host, owner: "\(organization)/\(project.name)", name: repository.name, webURL: link)
    }

    private static func onOrganization(_ link: String, organization: String) -> URL? {
        guard let url = URL(string: link), url.scheme?.lowercased() == "https",
            url.host?.lowercased() == RESTClient.host, url.port == nil, url.user == nil, url.password == nil,
            url.pathComponents.dropFirst().first?.lowercased() == organization.lowercased()
        else { return nil }
        return url
    }

    // MARK: Pull requests

    static func isFromFork(_ pullRequest: PullRequest) -> Bool {
        guard let source = pullRequest.forkSource else { return false }
        return source.repository?.id != pullRequest.repository?.id
    }

    /// The text comments of the pull request's creator, in live threads. A comment needs content and a date.
    static func comments(_ threads: [CommentThread], creatorID: String?, author: String) -> [PullRequestComment] {
        guard let creator = creatorID?.lowercased(), !creator.isEmpty else { return [] }
        return threads.filter { $0.isDeleted != true }.flatMap { $0.comments ?? [] }.compactMap { comment in
            guard comment.commentType == "text", comment.isDeleted != true,
                comment.author?.id?.lowercased() == creator, let body = comment.content,
                let updatedAt = comment.lastUpdatedDate
            else { return nil }
            return PullRequestComment(author: author, body: body, updatedAt: updatedAt)
        }
    }

    // swiftlint:disable function_parameter_count
    /// The single pull request, when there is one, wins for `body`, `labels`, `title`, `sourceRefName`, `isDraft`,
    /// `reviewers` and `mergeStatus`; the list fills in what it lacks. `repository.owner` is
    /// `<organisation>/<project>`. Nil when the number is not positive or the link cannot be built.
    static func snapshot(
        list: PullRequest, detail: PullRequest?, repository: RepositoryRef, organization: String, me viewer: String,
        records: [PolicyEvaluation], threads: [CommentThread]
    ) -> PullRequestSnapshot? {
        guard list.pullRequestId > 0,
            let project = repository.owner.split(separator: "/", maxSplits: 1).last.map(String.init),
            let link = webURL(
                organization: organization, project: project, repository: repository.name, id: list.pullRequestId)
        else { return nil }
        let author = list.createdBy?.displayName ?? ""
        return PullRequestSnapshot(
            platform: .azureDevOps,
            repository: repository,
            number: list.pullRequestId,
            title: detail?.title ?? list.title,
            body: detail?.description ?? list.description ?? "",
            webURL: link,
            author: author,
            headBranch: headBranch(detail?.sourceRefName ?? list.sourceRefName),
            // The detail says it for certain; the list may leave `forkSource` out.
            isFromFork: isFromFork(detail ?? list),
            labels: (detail?.labels ?? list.labels ?? []).map(\.name),
            createdAt: list.creationDate,
            updatedAt: list.creationDate,
            isDraft: detail?.isDraft ?? list.isDraft ?? false,
            ci: ci(records),
            review: review(reviewers: detail?.reviewers ?? list.reviewers ?? [], me: viewer, records: records),
            mergeable: mergeable(detail?.mergeStatus ?? list.mergeStatus),
            commitMessages: [],
            hasLinkedSecurityAlert: false,
            comments: comments(threads, creatorID: list.createdBy?.id, author: author)
        )
    }
    // swiftlint:enable function_parameter_count
}
