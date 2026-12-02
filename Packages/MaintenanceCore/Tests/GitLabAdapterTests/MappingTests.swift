import AdapterSupport
import Foundation
import MaintenanceCore
import Testing

@testable import GitLabAdapter

@Suite("GitLab adapter: mapping")
struct MappingTests {
    static let host = "gitlab.com"
    /// The account of the hand-written entries in `merge-requests.json`.
    static let viewer = "watch-owner"

    // MARK: Recorded answers

    /// The merge requests of `merge-requests.json`, read through the client as the adapter reads them.
    private func recorded() async throws -> MergeRequestsPayload {
        let stub = Stub([try Fixture.answer("merge-requests")])
        let client = makeClient(stub, host: Self.host)
        let variables: [String: GraphQLValue] = [
            "path0": .string("gitlab-org/frontend/renovate-gitlab-bot"), "path1": .string("gitlab-org/gitlab-runner"),
            "first": .int(Queries.mergeRequestsPerPage),
        ]
        return try await client.run(
            Queries.mergeRequests(count: 2), variables: variables, as: MergeRequestsPayload.self
        )
        .payload
    }

    private func snapshot(_ iid: String, viewer: String = viewer) async throws -> PullRequestSnapshot {
        let payload = try await recorded()
        for project in payload.projects.values {
            let nodes = project.mergeRequests?.nodes ?? []
            if let node = nodes.compactMap({ $0?.value }).first(where: { $0.iid == iid }) {
                return try #require(
                    Mapping.snapshot(from: node, project: project.project, host: Self.host, viewer: viewer))
            }
        }
        Issue.record("No merge request \(iid) in the fixture")
        throw CancellationError()
    }

    @Test("every row of the mapping table, from a recorded merge request in a nested group")
    func mappingTable() async throws {
        let snapshot = try await snapshot("1832")

        #expect(snapshot.platform == .gitLab)
        #expect(snapshot.repository.host == "gitlab.com")
        #expect(snapshot.repository.owner == "gitlab-org/frontend")
        #expect(snapshot.repository.name == "renovate-gitlab-bot")
        #expect(
            snapshot.repository.webURL.absoluteString == "https://gitlab.com/gitlab-org/frontend/renovate-gitlab-bot")
        #expect(snapshot.number == 1832)
        #expect(snapshot.title == "Security: Update http-cache-semantics from 4.1.1 to 4.3.0")
        #expect(snapshot.body.hasPrefix("## Security Dependency Update\n\nThis merge request was automatically"))
        #expect(
            snapshot.webURL.absoluteString
                == "https://gitlab.com/gitlab-org/frontend/renovate-gitlab-bot/-/merge_requests/1832")
        #expect(snapshot.author == "service_account_project_15445883_49f1d03a067ea05dbf8ebd0036e6b435")
        #expect(snapshot.headBranch == "dependency-management/http-cache-semantics-4.x")
        #expect(
            snapshot.labels == [
                "automation:bot-authored", "automation:prevent-auto-close", "maintenance::dependency",
                "source::sca-auto-remediation", "type::maintenance",
            ])
        #expect(snapshot.createdAt == Date(timeIntervalSince1970: 1_795_644_402))
        #expect(snapshot.updatedAt == Date(timeIntervalSince1970: 1_796_120_055))
        #expect(!snapshot.isDraft)
        #expect(snapshot.ci == .none)
        #expect(snapshot.review == .reviewRequired)
        #expect(snapshot.mergeable == .clean)
        #expect(snapshot.commitMessages.isEmpty)
        #expect(!snapshot.hasLinkedSecurityAlert)
        #expect(snapshot.comments.isEmpty)
    }

    @Test("the recorded merge requests map pipeline, draft, approval and conflict as GitLab reports them")
    func recordedStates() async throws {
        let renovate = try await snapshot("8026")
        #expect(renovate.repository.owner == "gitlab-org")
        #expect(renovate.repository.name == "gitlab-runner")
        #expect(renovate.author == "gitlab-dependency-update-bot")
        #expect(renovate.headBranch == "renovate/gitlab.com-gitlab-org-labkit-v2-2.x")
        #expect(renovate.ci == .passing)

        let draft = try await snapshot("8049")
        #expect(draft.isDraft)
        #expect(draft.ci == .failing)

        // Approved by others: not the owner's approval.
        let approved = try await snapshot("8045")
        #expect(approved.ci == .pending)
        #expect(approved.review == ReviewState.none)

        #expect(try await snapshot("8027").mergeable == .conflicting)
        // A draft whose mergeability GitLab has not checked yet.
        #expect(try await snapshot("1840").mergeable == .unknown)
    }

    @Test("the hand-written entries: the owner's approval and the owner's change request")
    func writtenReviewStates() async throws {
        let approved = try await snapshot("9001")
        #expect(approved.review == .approved)
        // A null entry inside the labels is dropped.
        #expect(approved.labels == ["dependencies", "security"])

        let changes = try await snapshot("9002")
        #expect(changes.review == .changesRequested)
        #expect(changes.author == "")
        #expect(changes.body == "")
        #expect(changes.ci == .none)
        #expect(changes.mergeable == .unknown)
        // The viewer's name is compared without case.
        #expect(try await snapshot("9001", viewer: "Watch-Owner").review == .approved)
    }

    @Test("an entry that cannot be decoded and a null entry are skipped, the rest of the page is kept")
    func tolerantDecoding() async throws {
        let payload = try await recorded()
        let page = try #require(payload.projects[0]?.mergeRequests)

        #expect(page.nodes?.count == 6)
        #expect(page.nodes?.compactMap { $0?.value }.map(\.iid) == ["1840", "1832", "9001", "9002"])
        #expect(page.pageInfo.hasNextPage == false)
        #expect(payload.projects[1]?.mergeRequests?.pageInfo.hasNextPage == true)
        #expect(payload.projects[1]?.mergeRequests?.pageInfo.endCursor?.isEmpty == false)
        #expect(payload.projects[1]?.project.fullPath == "gitlab-org/gitlab-runner")
    }

    @Test("a project the token cannot read comes back as null and is left out")
    func unreadableProject() async throws {
        let body = Data(#"{"data":{"p0":null,"p1":{"fullPath":"a/b","isForked":false}}}"#.utf8)
        let client = makeClient(Stub([.http(body: body)]), host: Self.host)

        let payload = try await client.run(Queries.mergeRequests(count: 2), as: MergeRequestsPayload.self).payload

        #expect(payload.projects[0] == nil)
        #expect(payload.projects[1]?.project.fullPath == "a/b")
        #expect(payload.projects[1]?.mergeRequests == nil)
    }

    // MARK: Other answers

    @Test("the account, project pages and notes decode")
    func otherAnswers() async throws {
        let stub = Stub([])
        for name in ["current-user", "projects-page-1", "projects-page-2", "notes"] {
            stub.append(try Fixture.answer(name))
        }
        let client = makeClient(stub, host: Self.host)

        let user = try await client.run(Queries.currentUser, as: CurrentUserPayload.self).payload
        #expect(user.currentUser?.username == "watch-owner")
        #expect(user.currentUser?.name == "Watch Owner")

        let first = try await client.run(Queries.projects, as: ProjectsPayload.self).payload.projects
        #expect(first?.pageInfo.hasNextPage == true)
        #expect(first?.nodes?.compactMap { $0?.value }.map(\.isFork) == [true, false])
        let second = try await client.run(Queries.projects, as: ProjectsPayload.self).payload.projects
        #expect(second?.pageInfo.hasNextPage == false)
        let archived = second?.nodes?.compactMap { $0?.value }.first
        #expect(archived?.fullPath == "gitlab-org/frontend/rfcs")
        #expect(archived?.archived == true)

        let notes = try await client.run(Queries.notes, as: NotesPayload.self).payload
        let node = try #require(notes.project?.mergeRequests?.nodes?.first??.value)
        #expect(node.iid == "8026")
        // The note without a timestamp is skipped.
        #expect(node.notes?.nodes?.compactMap { $0?.value }.count == 4)
    }

    @Test("comments leave out system notes; a note without author gets an empty author")
    func comments() async throws {
        let client = makeClient(Stub([try Fixture.answer("notes")]), host: Self.host)
        let payload = try await client.run(Queries.notes, as: NotesPayload.self).payload
        let node = try #require(payload.project?.mergeRequests?.nodes?.first??.value)

        let comments = Mapping.comments(from: node.notes?.nodes?.compactMap { $0?.value } ?? [])

        #expect(comments.map(\.author) == ["gitlab-dependency-update-bot", "maintenance-agent", ""])
        #expect(comments[1].body.hasPrefix("<!-- maintenance-agent:status v1 -->"))
        #expect(comments[1].updatedAt == Date(timeIntervalSince1970: 1_796_112_000))
        #expect(comments[2].body == "A note by a deleted account.")
    }

    // MARK: Enum values

    @Test("pipeline status")
    func ciStatus() {
        #expect(Mapping.ciStatus("SUCCESS") == .passing)
        #expect(Mapping.ciStatus("FAILED") == .failing)
        let pending = [
            "CREATED", "WAITING_FOR_RESOURCE", "PREPARING", "WAITING_FOR_CALLBACK", "PENDING", "RUNNING", "MANUAL",
            "SCHEDULED", "CANCELING",
        ]
        for status in pending {
            #expect(Mapping.ciStatus(status) == .pending, "\(status)")
        }
        for status in ["CANCELED", "SKIPPED", nil, "SOMETHING_NEW"] {
            #expect(Mapping.ciStatus(status) == CIStatus.none, "\(status ?? "nil")")
        }
    }

    @Test("review state, in its order")
    func reviewState() {
        let changes = ["owner": "REQUESTED_CHANGES"]
        // 1. The owner's approval wins, even over the owner's own change request.
        #expect(
            Mapping.reviewState(viewer: "owner", approvedBy: ["Owner"], reviewerStates: changes, approved: false)
                == .approved)
        // 2. The owner's change request.
        #expect(
            Mapping.reviewState(viewer: "Owner", approvedBy: [], reviewerStates: changes, approved: true)
                == .changesRequested)
        // 3. GitLab says "not approved": required approvals are missing, or nobody has approved yet.
        #expect(
            Mapping.reviewState(
                viewer: "owner", approvedBy: [], reviewerStates: ["owner": "UNREVIEWED"], approved: false)
                == .reviewRequired)
        // 4. Otherwise none.
        #expect(Mapping.reviewState(viewer: "owner", approvedBy: [], reviewerStates: [:], approved: true) == .none)
        #expect(Mapping.reviewState(viewer: "owner", approvedBy: [], reviewerStates: [:], approved: nil) == .none)
        // Another user's approval or change request is not the owner's.
        #expect(
            Mapping.reviewState(
                viewer: "owner", approvedBy: ["someone"], reviewerStates: ["someone": "REQUESTED_CHANGES"],
                approved: true) == .none)
    }

    @Test("mergeability")
    func mergeable() {
        #expect(Mapping.mergeable(conflicts: true, detailedStatus: nil) == .conflicting)
        #expect(Mapping.mergeable(conflicts: false, detailedStatus: nil) == .clean)
        #expect(Mapping.mergeable(conflicts: false, detailedStatus: "MERGEABLE") == .clean)
        #expect(Mapping.mergeable(conflicts: nil, detailedStatus: "MERGEABLE") == .unknown)
        for status in ["CHECKING", "UNCHECKED", "PREPARING"] {
            #expect(Mapping.mergeable(conflicts: false, detailedStatus: status) == .unknown, "\(status)")
        }
    }

    // MARK: Untrusted values

    private static let project = ProjectNode(
        fullPath: "group/subgroup/project", webUrl: "https://gitlab.example.com/group/subgroup/project",
        archived: false, isFork: false)

    /// A valid merge request of `project` on `gitlab.example.com`, with some fields changed.
    private func node(_ changes: [String: Any] = [:]) throws -> MergeRequestNode {
        var object: [String: Any] = [
            "iid": "7", "title": "Update x", "description": "Body",
            "webUrl": "https://gitlab.example.com/group/subgroup/project/-/merge_requests/7",
            "createdAt": "2026-11-29T08:00:00Z", "updatedAt": "2026-11-30T09:30:00Z", "draft": false,
            "sourceBranch": "renovate/x", "author": ["username": "renovate-bot"],
            "labels": ["nodes": [["title": "dependencies"]]], "headPipeline": ["status": "SUCCESS"],
        ]
        object.merge(changes) { _, new in new }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(MergeRequestNode.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func map(_ node: MergeRequestNode, project: ProjectNode = project) -> PullRequestSnapshot? {
        Mapping.snapshot(from: node, project: project, host: "gitlab.example.com", viewer: "owner")
    }

    @Test("a missing author, pipeline or null label is no reason to drop a merge request")
    func absentValues() throws {
        let snapshot = try #require(
            map(try node(["author": NSNull(), "headPipeline": NSNull(), "labels": ["nodes": [NSNull()]]])))

        #expect(snapshot.author == "")
        #expect(snapshot.ci == .none)
        #expect(snapshot.labels.isEmpty)
        #expect(snapshot.repository.owner == "group/subgroup")
        #expect(snapshot.repository.name == "project")
    }

    @Test(
        "a merge request whose link is missing, not https or on another host is dropped",
        arguments: [
            nil, "http://gitlab.example.com/group/subgroup/project/-/merge_requests/7",
            "https://evil.example.com/group/subgroup/project/-/merge_requests/7", "not a url",
        ] as [String?])
    func foreignLink(_ webUrl: String?) throws {
        #expect(try map(node()) != nil)
        #expect(map(try node(["webUrl": webUrl ?? NSNull()])) == nil)
    }

    @Test("a project whose link is on another host drops its merge requests")
    func foreignProject() throws {
        var project = Self.project
        project.webUrl = "https://evil.example.com/group/subgroup/project"
        #expect(map(try node(), project: project) == nil)
        project.webUrl = nil
        #expect(map(try node(), project: project) == nil)
    }

    @Test("an iid that is not a positive integer drops the merge request", arguments: ["abc", "0", "-3", "+3", ""])
    func invalidIid(_ iid: String) throws {
        #expect(map(try node(["iid": iid])) == nil)
    }

}

// MARK: Paths

extension MappingTests {

    @Test(
        "valid paths", arguments: ["group", "group/project", "group/sub/sub2/project", "my.group/my_project-1"])
    func validPath(_ path: String) {
        #expect(Mapping.isValidPath(path))
    }

    @Test(
        "invalid paths",
        arguments: [
            "", "/a", "a/", "a//b", "a/../b", "a/./b", "a b/c", "a\"/b", "a/b\n", "ä/b",
            String(repeating: "a", count: 256),
        ])
    func invalidPath(_ path: String) {
        #expect(!Mapping.isValidPath(path))
    }

    @Test("a path of 255 characters is still valid")
    func longestPath() {
        #expect(Mapping.isValidPath(String(repeating: "a", count: 255)))
    }

    @Test("a full path splits at its last slash")
    func split() {
        let parts = Mapping.split(fullPath: "group/sub/project")
        #expect(parts?.owner == "group/sub")
        #expect(parts?.name == "project")
        #expect(Mapping.split(fullPath: "group/project")?.owner == "group")
        #expect(Mapping.split(fullPath: "project") == nil)
    }
}
