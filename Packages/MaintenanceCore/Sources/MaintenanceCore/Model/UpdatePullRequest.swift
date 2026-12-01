import Foundation

/// The platform-neutral model of one open dependency-update pull request.
///
/// Adapters map platform data onto this type. The core and the UI know nothing else.
public struct UpdatePullRequest: Identifiable, Hashable, Codable, Sendable {
    public let id: PullRequestID
    public let repository: RepositoryRef
    public let number: Int
    public let title: String
    public let webURL: URL
    public let author: String
    public let createdAt: Date
    public let updatedAt: Date
    public let isDraft: Bool
    public let origin: Origin
    /// One or more; grouped updates carry several.
    public let updates: [PackageUpdate]
    /// The highest type of all contained updates.
    public let updateType: UpdateType
    public let isSecurity: Bool
    public let ci: CIStatus
    public let review: ReviewState
    public let mergeable: Mergeable
    /// From the agent convention, if present.
    public let agent: AgentInfo?

    public init(
        id: PullRequestID,
        repository: RepositoryRef,
        number: Int,
        title: String,
        webURL: URL,
        author: String,
        createdAt: Date,
        updatedAt: Date,
        isDraft: Bool,
        origin: Origin,
        updates: [PackageUpdate],
        updateType: UpdateType,
        isSecurity: Bool,
        ci: CIStatus,
        review: ReviewState,
        mergeable: Mergeable,
        agent: AgentInfo?
    ) {
        self.id = id
        self.repository = repository
        self.number = number
        self.title = title
        self.webURL = webURL
        self.author = author
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDraft = isDraft
        self.origin = origin
        self.updates = updates
        self.updateType = updateType
        self.isSecurity = isSecurity
        self.ci = ci
        self.review = review
        self.mergeable = mergeable
        self.agent = agent
    }
}

extension UpdatePullRequest {
    func with(review: ReviewState) -> UpdatePullRequest {
        UpdatePullRequest(
            id: id, repository: repository, number: number, title: title, webURL: webURL, author: author,
            createdAt: createdAt, updatedAt: updatedAt, isDraft: isDraft, origin: origin, updates: updates,
            updateType: updateType, isSecurity: isSecurity, ci: ci, review: review, mergeable: mergeable,
            agent: agent
        )
    }
}
