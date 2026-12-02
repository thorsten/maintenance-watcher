import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

@Suite("Azure DevOps adapter: mapping")
struct MappingTests {
    static let viewerID = TestIDs.viewerID
    static let buildType = TestIDs.buildType

    private func record(_ status: String?, _ type: String?) -> PolicyEvaluation {
        PolicyEvaluation(status: status, typeID: type)
    }

    @Test(
        "headBranch",
        arguments: [
            ("refs/heads/renovate/lodash-4.x", "renovate/lodash-4.x"), ("renovate/x", "renovate/x"), (nil, ""),
        ] as [(String?, String)])
    func headBranch(_ ref: String?, _ expected: String) {
        #expect(Mapping.headBranch(ref) == expected)
    }

    @Test(
        "mergeable",
        arguments: [
            ("conflicts", Mergeable.conflicting), ("succeeded", .clean), ("queued", .unknown), ("notSet", .unknown),
            ("rejectedByPolicy", .unknown), ("failure", .unknown), (nil, .unknown), ("whatever", .unknown),
        ] as [(String?, Mergeable)])
    func mergeable(_ status: String?, _ expected: Mergeable) {
        #expect(Mapping.mergeable(status) == expected)
    }

    // MARK: Links

    @Test("web URL")
    func webURL() {
        let url = Mapping.webURL(organization: "contoso", project: "My Project", repository: "a/b", id: 7)
        #expect(url?.absoluteString == "https://dev.azure.com/contoso/My%20Project/_git/a%2Fb/pullrequest/7")
    }

    @Test("no web URL for an invalid organisation or an empty name")
    func webURLInvalid() {
        #expect(Mapping.webURL(organization: "-x", project: "p", repository: "r", id: 1) == nil)
        #expect(Mapping.webURL(organization: "contoso", project: "", repository: "r", id: 1) == nil)
        #expect(Mapping.webURL(organization: "contoso", project: "p", repository: "", id: 1) == nil)
    }

    // MARK: Repository

    private func repository(webUrl: String?, project: Project? = Project(id: "p-1", name: "My Project")) -> Repository {
        Repository(id: "r-1", name: "web shop", webUrl: webUrl, project: project)
    }

    @Test("a repository with a good web URL")
    func repositoryRef() {
        let url = "https://dev.azure.com/contoso/My%20Project/_git/web%20shop"
        let ref = Mapping.repositoryRef(repository(webUrl: url), organization: "contoso")
        #expect(ref?.owner == "contoso/My Project")
        #expect(ref?.name == "web shop")
        #expect(ref?.host == "dev.azure.com")
        #expect(ref?.webURL.absoluteString == url)
    }

    @Test("the organisation in the web URL is compared without case")
    func repositoryRefCase() {
        let url = "https://dev.azure.com/CONTOSO/My%20Project/_git/web%20shop"
        #expect(Mapping.repositoryRef(repository(webUrl: url), organization: "contoso") != nil)
    }

    @Test("a missing web URL is built (unconfirmed assumption)")
    func repositoryRefBuilt() {
        let ref = Mapping.repositoryRef(repository(webUrl: nil), organization: "contoso")
        #expect(ref?.webURL.absoluteString == "https://dev.azure.com/contoso/My%20Project/_git/web%20shop")
        #expect(ref?.owner == "contoso/My Project")
    }

    @Test(
        "a web URL that fails the check skips the repository",
        arguments: [
            "http://dev.azure.com/contoso/p/_git/r", "https://evil.example/contoso/p/_git/r",
            "https://dev.azure.com/fabrikam/p/_git/r", "https://dev.azure.com", "not a url", "",
        ])
    func repositoryRefRejected(_ url: String) {
        #expect(Mapping.repositoryRef(repository(webUrl: url), organization: "contoso") == nil)
    }

    @Test("a repository without a project is skipped")
    func repositoryRefNoProject() {
        #expect(Mapping.repositoryRef(repository(webUrl: nil, project: nil), organization: "contoso") == nil)
    }

    // MARK: Fork

    private func pullRequest(
        id: Int = 7, repository: Repository? = nil, forkSource: ForkSource? = nil, createdBy: Identity? = nil,
        description: String? = nil, labels: [Label]? = nil
    ) -> PullRequest {
        PullRequest(
            pullRequestId: id, title: "Update lodash", description: description, sourceRefName: "refs/heads/x",
            isDraft: false, mergeStatus: "succeeded", creationDate: Date(timeIntervalSince1970: 1_796_000_000),
            createdBy: createdBy, reviewers: nil, labels: labels, forkSource: forkSource, repository: repository)
    }

    @Test("fork")
    func fork() {
        let target = repository(webUrl: nil)
        let same = ForkSource(repository: ForkRepository(id: "r-1"))
        let other = ForkSource(repository: ForkRepository(id: "r-2"))
        #expect(!Mapping.isFromFork(pullRequest(repository: target)))
        #expect(!Mapping.isFromFork(pullRequest(repository: target, forkSource: same)))
        #expect(Mapping.isFromFork(pullRequest(repository: target, forkSource: other)))
    }

    // MARK: Comments

    private func thread(deleted: Bool? = false, _ comments: [ThreadComment]) -> CommentThread {
        CommentThread(isDeleted: deleted, comments: comments)
    }

    private func comment(
        author: String? = MappingTests.viewerID, content: String? = "status", type: String? = "text",
        deleted: Bool? = false
    ) -> ThreadComment {
        ThreadComment(
            author: author.map { Identity(id: $0, displayName: nil) }, content: content, commentType: type,
            isDeleted: deleted, lastUpdatedDate: Date(timeIntervalSince1970: 1_796_000_100))
    }

    @Test("only the creator's text comments of live threads")
    func comments() {
        let threads = [
            thread([comment(), comment(type: "system"), comment(deleted: true), comment(author: "other")]),
            thread(deleted: true, [comment(content: "in a deleted thread")]),
            thread([comment(author: Self.viewerID.uppercased(), content: "second")]),
        ]
        let result = Mapping.comments(threads, creatorID: Self.viewerID, author: "Renovate Bot")
        #expect(result.map(\.body) == ["status", "second"])
        #expect(result.allSatisfy { $0.author == "Renovate Bot" })
        #expect(result[0].updatedAt == Date(timeIntervalSince1970: 1_796_000_100))
    }

    @Test("no creator, no comments; a comment without content is skipped")
    func commentsEdge() {
        let threads = [thread([comment(), comment(content: nil)])]
        #expect(Mapping.comments(threads, creatorID: nil, author: "a").isEmpty)
        #expect(Mapping.comments(threads, creatorID: "", author: "a").isEmpty)
        #expect(Mapping.comments(threads, creatorID: Self.viewerID, author: "a").count == 1)
    }

    // MARK: Snapshot

    private func target() throws -> RepositoryRef {
        try #require(Mapping.repositoryRef(repository(webUrl: nil), organization: "contoso"))
    }

    private func snapshot(list: PullRequest, detail: PullRequest? = nil, threads: [CommentThread] = []) throws
        -> PullRequestSnapshot?
    {
        Mapping.snapshot(
            list: list, detail: detail, repository: try target(), organization: "contoso", me: Self.viewerID,
            records: [record("approved", Self.buildType)], threads: threads)
    }

    @Test("the snapshot")
    func snapshotFields() throws {
        let creator = Identity(id: Self.viewerID, displayName: "Renovate Bot")
        let list = pullRequest(createdBy: creator, description: "short", labels: [Label(name: "list")])
        let detail = pullRequest(createdBy: creator, description: "full", labels: [Label(name: "detail")])
        let snap = try #require(try snapshot(list: list, detail: detail, threads: [thread([comment()])]))
        #expect(snap.platform == .azureDevOps)
        #expect(snap.number == 7)
        #expect(snap.title == "Update lodash")
        #expect(snap.body == "full")
        #expect(snap.labels == ["detail"])
        #expect(snap.author == "Renovate Bot")
        #expect(snap.headBranch == "x")
        #expect(snap.createdAt == Date(timeIntervalSince1970: 1_796_000_000))
        #expect(snap.updatedAt == snap.createdAt)
        #expect(snap.mergeable == .clean)
        #expect(snap.ci == .passing)
        #expect(snap.commitMessages.isEmpty)
        #expect(!snap.hasLinkedSecurityAlert)
        #expect(snap.comments.map(\.author) == ["Renovate Bot"])
        #expect(
            snap.webURL.absoluteString == "https://dev.azure.com/contoso/My%20Project/_git/web%20shop/pullrequest/7")
    }

    @Test("without a detail the list supplies body and labels; without a creator the author is empty")
    func snapshotList() throws {
        let list = pullRequest(description: "short", labels: [Label(name: "list")])
        let snap = try #require(try snapshot(list: list))
        #expect(snap.body == "short")
        #expect(snap.labels == ["list"])
        #expect(snap.author == "")
        let none = try #require(try snapshot(list: pullRequest()))
        #expect(none.body == "")
        #expect(none.labels.isEmpty)
    }

    @Test("a pull request number that is not positive has no snapshot", arguments: [0, -3])
    func snapshotInvalid(_ id: Int) throws {
        #expect(try snapshot(list: pullRequest(id: id)) == nil)
    }
}
