import Foundation

/// What an adapter read about one open pull request, before the core has decided whether it is a
/// dependency update.
///
/// The adapter fills this from platform data and adds no interpretation. Every text field is untrusted
/// input from a repository.
public struct PullRequestSnapshot: Hashable, Codable, Sendable {
    public var platform: Platform
    public var repository: RepositoryRef
    public var number: Int
    public var title: String
    public var body: String
    public var webURL: URL
    /// The author's login, for example `dependabot[bot]`.
    public var author: String
    public var headBranch: String
    /// True when the head branch is not in the repository itself. Anyone can open such a pull request and
    /// name its branch freely, so the branch rules of the classification do not apply to it.
    public var isFromFork: Bool
    public var labels: [String]
    public var createdAt: Date
    public var updatedAt: Date
    public var isDraft: Bool
    public var ci: CIStatus
    /// The owner's review state.
    public var review: ReviewState
    public var mergeable: Mergeable
    /// Full commit messages of the pull request. Dependabot writes its metadata block there.
    public var commitMessages: [String]
    /// True when an open security alert of the repository links to this pull request.
    public var hasLinkedSecurityAlert: Bool
    /// Comments on the pull request. An adapter needs to fill them for agent-prepared pull requests only;
    /// the core looks for the agent's status comment there.
    public var comments: [PullRequestComment]

    public init(
        platform: Platform,
        repository: RepositoryRef,
        number: Int,
        title: String,
        body: String = "",
        webURL: URL,
        author: String,
        headBranch: String,
        isFromFork: Bool = false,
        labels: [String] = [],
        createdAt: Date,
        updatedAt: Date,
        isDraft: Bool = false,
        ci: CIStatus = .none,
        review: ReviewState = .none,
        mergeable: Mergeable = .unknown,
        commitMessages: [String] = [],
        hasLinkedSecurityAlert: Bool = false,
        comments: [PullRequestComment] = []
    ) {
        self.platform = platform
        self.repository = repository
        self.number = number
        self.title = title
        self.body = body
        self.webURL = webURL
        self.author = author
        self.headBranch = headBranch
        self.isFromFork = isFromFork
        self.labels = labels
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDraft = isDraft
        self.ci = ci
        self.review = review
        self.mergeable = mergeable
        self.commitMessages = commitMessages
        self.hasLinkedSecurityAlert = hasLinkedSecurityAlert
        self.comments = comments
    }
}

/// One comment on a pull request, as an adapter read it. Untrusted input from a repository.
public struct PullRequestComment: Hashable, Codable, Sendable {
    /// The author's login. Empty for a deleted account.
    public var author: String
    public var body: String
    public var updatedAt: Date

    public init(author: String, body: String, updatedAt: Date) {
        self.author = author
        self.body = body
        self.updatedAt = updatedAt
    }
}
