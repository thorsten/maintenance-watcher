import Foundation
import MaintenanceCore
import Testing

@testable import GitLabAdapter

/// A small GitLab instance for the adapter tests. It answers the adapter's queries from its projects, merge
/// requests and notes, page by page and in any order, as GitLab would. Written by hand following GitLab's
/// schema (`docs/GITLAB-QUERIES.md`); every user name in it is invented.
final class FakeGitLab: @unchecked Sendable {
    static let host = "gitlab.example.com"

    struct Project {
        var path: String
        var archived = false
        var fork = false
        /// `false` for a project the account can read without being a member, such as an extra repository.
        var member = true
        var mergeRequests: [[String: Any]] = []
    }

    /// The account of the token; `nil` is GitLab's answer for a token it does not accept.
    var user: String? = "alice"
    var projects: [Project]
    /// The notes of a merge request, by `path!iid`.
    var notes: [String: [[String: Any]]] = [:]
    /// Answers a request in place of the instance; `nil` lets the instance answer.
    var intercept: (Stub.Request) -> Stub.Answer? = { _ in nil }

    init(_ projects: [Project]) {
        self.projects = projects
    }

    func stub() -> Stub {
        Stub { [self] request in answer(request) }
    }

    func answer(_ request: Stub.Request) -> Stub.Answer {
        if let answer = intercept(request) { return answer }
        let data: Any
        switch request.query {
        case Queries.currentUser:
            data = ["currentUser": Self.orNull(user.map { ["username": $0, "name": "Alice Example"] })]
        case Queries.projects:
            data = ["projects": projectsPage(request.variables)]
        case Queries.notes:
            data = ["project": notesProject(request.variables)]
        case Queries.mergeRequests(count: request.paths.count) where !request.paths.isEmpty:
            data = mergeRequests(request)
        default:
            // A document the instance does not know.
            return .http(status: 599, body: Data())
        }
        return Self.json(["data": data])
    }

    // MARK: Answers

    private func projectsPage(_ variables: [String: Any]) -> [String: Any] {
        let members = projects.filter(\.member)
        let start = (variables["after"] as? String).flatMap { Int($0.dropFirst("projects-".count)) } ?? 0
        let end = min(start + (variables["first"] as? Int ?? 100), members.count)
        let nodes = members[min(start, end)..<end].map { project -> [String: Any] in
            [
                "fullPath": project.path, "webUrl": Self.url(project.path), "archived": project.archived,
                "isForked": project.fork,
            ]
        }
        return Self.page(nodes: nodes, hasNextPage: end < members.count, endCursor: "projects-\(end)")
    }

    private func mergeRequests(_ request: Stub.Request) -> [String: Any] {
        var data: [String: Any] = [:]
        for (index, path) in request.paths.enumerated() {
            guard let project = project(path) else {
                data["p\(index)"] = NSNull()
                continue
            }
            let all = project.mergeRequests
            let after = request.variables["after\(index)"] as? String
            let start = after.flatMap { Int($0.dropFirst("mr-".count)) } ?? 0
            let end = min(start + (request.variables["first"] as? Int ?? 100), all.count)
            data["p\(index)"] = Self.project(
                project, mergeRequests: Array(all[min(start, end)..<end]), hasNextPage: end < all.count,
                endCursor: "mr-\(end)")
        }
        return data
    }

    private func notesProject(_ variables: [String: Any]) -> Any {
        guard let path = variables["path"] as? String, let project = project(path) else { return NSNull() }
        let iids = variables["iids"] as? [String] ?? []
        let nodes = iids.filter { iid in project.mergeRequests.contains { $0["iid"] as? String == iid } }.map {
            ["iid": $0, "notes": ["nodes": notes["\(project.path)!\($0)"] ?? []]] as [String: Any]
        }
        return ["mergeRequests": ["nodes": nodes]]
    }

    private func project(_ path: String) -> Project? {
        projects.first { $0.path.lowercased() == path.lowercased() }
    }

    // MARK: Building blocks

    static func url(_ path: String) -> String { "https://\(host)/\(path)" }

    /// The value, or JSON `null`.
    static func orNull(_ value: (some Any)?) -> Any { value.map { $0 as Any } ?? NSNull() }

    static func json(_ object: [String: Any]) -> Stub.Answer {
        .http(body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data())
    }

    static func page(nodes: [Any], hasNextPage: Bool, endCursor: String?) -> [String: Any] {
        ["pageInfo": ["hasNextPage": hasNextPage, "endCursor": Self.orNull(endCursor)], "nodes": nodes]
    }

    /// A project of an answer to `MergeRequests`, with one page of merge requests.
    static func project(
        _ project: Project, mergeRequests: [Any], hasNextPage: Bool = false, endCursor: String? = nil
    ) -> [String: Any] {
        [
            "fullPath": project.path, "webUrl": url(project.path), "archived": project.archived,
            "isForked": project.fork,
            "mergeRequests": page(nodes: mergeRequests, hasNextPage: hasNextPage, endCursor: endCursor),
        ]
    }

    /// An open merge request. By default a Renovate update from a branch of the project itself.
    static func mergeRequest(
        _ iid: Int,
        in path: String,
        title: String = "chore(deps): update dependency lodash to v4.17.21",
        author: String? = "renovate-bot",
        branch: String = "renovate/lodash-4.x",
        labels: [String] = [],
        approved: Bool = true,
        approvedBy: [String] = [],
        reviewers: [String: String] = [:],
        sourceProjectId: Int? = 7,
        targetProjectId: Int? = 7
    ) -> [String: Any] {
        [
            "iid": String(iid), "title": title, "description": "Updates a dependency.",
            "webUrl": url("\(path)/-/merge_requests/\(iid)"),
            "createdAt": "2026-11-30T08:00:00Z", "updatedAt": "2026-11-30T09:00:00Z", "draft": false,
            "sourceBranch": branch,
            "sourceProjectId": Self.orNull(sourceProjectId), "targetProjectId": Self.orNull(targetProjectId),
            "author": Self.orNull(author.map { ["username": $0] }),
            "labels": ["nodes": labels.map { ["title": $0] }],
            "headPipeline": ["status": "SUCCESS"],
            "approved": approved,
            "approvedBy": ["nodes": approvedBy.map { ["username": $0] }],
            "conflicts": false, "detailedMergeStatus": "MERGEABLE",
            "reviewers": [
                "nodes": reviewers.map { ["username": $0.key, "mergeRequestInteraction": ["reviewState": $0.value]] }
            ],
        ]
    }

    /// A merge request a person opened for a change of their own: no dependency update.
    static func feature(_ iid: Int, in path: String) -> [String: Any] {
        mergeRequest(iid, in: path, title: "Improve the README", author: "bob-example", branch: "docs/readme")
    }

    static func note(by author: String?, _ body: String, at time: String, system: Bool = false) -> [String: Any] {
        ["author": Self.orNull(author.map { ["username": $0] }), "body": body, "updatedAt": time, "system": system]
    }

    /// The agent's status note (agent convention, level 2).
    static func status(_ result: String) -> String {
        "<!-- maintenance-agent:status v1 -->\n```json\n{\"schema\": 1, \"result\": \"\(result)\"}\n```"
    }
}

extension Stub.Request {
    /// The project paths of a `MergeRequests` request, in the order of their aliases.
    var paths: [String] {
        (0..<variables.count).map { variables["path\($0)"] as? String }.prefix { $0 != nil }.compactMap { $0 }
    }

    var isMergeRequests: Bool { query.hasPrefix("query MergeRequests(") }
}

extension Stub {
    var projectRequests: [Request] { requests.filter { $0.query == Queries.projects } }
    var mergeRequestRequests: [Request] { requests.filter(\.isMergeRequests) }
    var notesRequests: [Request] { requests.filter { $0.query == Queries.notes } }
}

/// Requests run one after the other by default, so that the order of requests is known.
func makeAdapter(
    _ stub: Stub,
    limits: GitLabAdapter.Limits = GitLabAdapter.Limits(
        projectPageSize: 2, projectsPerRequest: 2, mergeRequestPageSize: 2, maxConcurrentRequests: 1),
    clock: TestClock = TestClock(recordingTime)
) -> Refreshing {
    let token = stub.token
    return Refreshing(
        GitLabAdapter(
            host: FakeGitLab.host, tokenProvider: { token }, session: stub.session, limits: limits,
            now: { clock.now }))
}

/// A repository named in the settings, on the fake instance unless another host is given.
func extra(_ owner: String, _ name: String, host: String = FakeGitLab.host) -> RepositoryRef {
    RepositoryRef(host: host, owner: owner, name: name, webURL: URL(fileURLWithPath: "/"))
}

/// The adapter under test. It keeps the diagnostics of its last successful refresh for the assertions; the
/// adapter itself keeps nothing between refreshes.
actor Refreshing {
    let adapter: GitLabAdapter
    private var last: RefreshDiagnostics?

    init(_ adapter: GitLabAdapter) {
        self.adapter = adapter
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        let result = try await adapter.refresh(in: scope)
        last = result.diagnostics
        return result.updates
    }

    /// `nil` until a refresh succeeded.
    func refreshDiagnostics() -> RefreshDiagnostics? { last }

    func checkAuth() async throws -> AccountInfo { try await adapter.checkAuth() }
    func discoverOwners() async throws -> [String] { try await adapter.discoverOwners() }
}
