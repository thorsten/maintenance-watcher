import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

/// Findings of the review of the mapping: identities without an id, comments decoded one by one, and the
/// address check of a repository.
@Suite("Azure DevOps mapping: identities, comments, addresses")
struct MappingFixTests {
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(AzureDate.decode)
        return decoder
    }()

    @Test("a creator without an id still decodes the pull request")
    func creatorWithoutID() throws {
        let json =
            #"{"pullRequestId": 1, "title": "t", "creationDate": "2026-12-01T10:00:00Z","#
            + #""createdBy": {"displayName": "Renovate Bot"}}"#

        let pull = try decoder.decode(PullRequest.self, from: Data(json.utf8))

        #expect(pull.createdBy?.id == nil)
        #expect(pull.createdBy?.displayName == "Renovate Bot")
    }

    @Test("one malformed comment does not lose the other comments of its thread")
    func lossyComments() throws {
        let json = """
            {"isDeleted": false, "comments": [
              {"author": {"id": "A"}, "content": "one", "commentType": "text",
               "lastUpdatedDate": "2026-12-01T10:00:00Z"},
              {"author": "not an identity", "content": 5},
              {"author": {"id": "A"}, "content": "two", "commentType": "text",
               "lastUpdatedDate": "2026-12-01T10:01:00Z"}
            ]}
            """

        let thread = try decoder.decode(CommentThread.self, from: Data(json.utf8))

        #expect(thread.comments?.compactMap { $0.content } == ["one", "two"])
    }

    @Test("a comment author without an id never matches, not even an empty creator id")
    func authorWithoutID() {
        let comment = ThreadComment(
            author: Identity(id: nil, displayName: "Agent"), content: "status", commentType: "text",
            isDeleted: false, lastUpdatedDate: Date(timeIntervalSince1970: 1_796_000_100))
        let threads = [CommentThread(isDeleted: false, comments: [comment])]

        #expect(Mapping.comments(threads, creatorID: "A", author: "Agent").isEmpty)
        #expect(Mapping.comments(threads, creatorID: "", author: "Agent").isEmpty)
    }

    @Test(
        "a web URL with a port or user information skips the repository",
        arguments: [
            "https://dev.azure.com:8443/contoso/p/_git/r", "https://user@dev.azure.com/contoso/p/_git/r",
            "https://user:secret@dev.azure.com/contoso/p/_git/r",
        ])
    func addressWithPortOrUser(_ url: String) {
        let repository = Repository(
            id: "r", name: "r", webUrl: url, isFork: nil, isDisabled: nil, project: Project(id: "p", name: "p"))

        #expect(Mapping.repositoryRef(repository, organization: "contoso") == nil)
    }

    private func pull(_ json: String) throws -> PullRequest {
        try decoder.decode(PullRequest.self, from: Data(json.utf8))
    }

    @Test("the detail's reviewers, merge status, draft flag, title and branch win; the list fills the gaps")
    func detailWins() throws {
        let head = #"{"pullRequestId": 7, "creationDate": "2026-12-01T10:00:00Z","#
        let list = try pull(
            head + #""title": "old", "sourceRefName": "refs/heads/old", "isDraft": true, "mergeStatus": "conflicts","#
                + #""reviewers": [{"id": "ME", "vote": 0}]}"#)
        let detail = try pull(
            head + #""title": "new", "sourceRefName": "refs/heads/renovate/new", "isDraft": false,"#
                + #""mergeStatus": "succeeded", "reviewers": [{"id": "ME", "vote": 10}]}"#)
        let sparse = try pull(head + #""title": "new"}"#)
        let url = try #require(URL(string: "https://dev.azure.com/contoso/p/_git/r"))
        let ref = RepositoryRef(host: "dev.azure.com", owner: "contoso/p", name: "r", webURL: url)

        let full = try #require(
            Mapping.snapshot(
                list: list, detail: detail, repository: ref, organization: "contoso", me: "me", records: [],
                threads: []))
        let partial = try #require(
            Mapping.snapshot(
                list: list, detail: sparse, repository: ref, organization: "contoso", me: "me", records: [],
                threads: []))

        #expect(full.title == "new")
        #expect(full.headBranch == "renovate/new")
        #expect(!full.isDraft)
        #expect(full.mergeable == .clean)
        #expect(full.review == .approved)
        #expect(partial.title == "new")
        #expect(partial.headBranch == "old")
        #expect(partial.isDraft)
        #expect(partial.mergeable == .conflicting)
        #expect(partial.review == ReviewState.none)
    }
}
