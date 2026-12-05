import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

/// A small Azure DevOps organisation for the adapter tests. It answers the adapter's requests from its
/// repositories, pull requests, evaluations and threads, by URL path, and records every request in its stub.
/// Written by hand from the reference (`docs/AZURE-DEVOPS-REQUESTS.md`), not recorded; every name in it is
/// invented.
final class FakeAzureDevOps: @unchecked Sendable {
    static let botID = "bbbbbbbb-2222-3333-4444-555555555555"
    static let agentID = "aaaaaaaa-2222-3333-4444-555555555555"
    static let personID = "cccccccc-2222-3333-4444-555555555555"

    struct PullRequest {
        var id: Int
        var title = "Update dependency lodash to v4.17.21"
        var author: String? = "Renovate Bot"
        var authorID: String? = FakeAzureDevOps.botID
        var branch = "renovate/lodash-4.x"
        var labels: [String] = []
        var description = "Updates a dependency."
        var isDraft = false
        var mergeStatus: String? = "succeeded"
        var reviewers: [[String: Any]]? = []
        /// A pull request from a fork of the repository.
        var fromFork = false
        /// The list leaves `forkSource` out; only the detail carries it (an unconfirmed assumption).
        var forkOnlyInDetail = false
        var evaluations: [[String: Any]] = []
        var threads: [[String: Any]] = []
    }

    struct Repository {
        var name: String
        var project: String
        var isFork = false
        var isDisabled = false
        /// `nil` leaves `webUrl` out of the answer.
        var webUrl: String?
        var hasProject = true
        var pullRequests: [PullRequest] = []

        init(_ name: String, in project: String, webUrl: String? = "", pullRequests: [PullRequest] = []) {
            self.name = name
            self.project = project
            // An empty text asks for the usual address.
            self.webUrl = webUrl == "" ? FakeAzureDevOps.webUrl(project: project, name: name) : webUrl
            self.pullRequests = pullRequests
        }

        var id: String { "repo-\(project)-\(name)" }
        var projectID: String { "project-\(project)" }
    }

    var viewerName: String? = "Ada Fabrikam"
    var repositories: [Repository]
    /// Whether the list of pull requests carries labels (an unconfirmed assumption of the adapter).
    var listCarriesLabels = true
    /// Extra entries of the repository list that are no valid repository.
    var malformedRepositories = 0
    /// Answers a request in place of the organisation; `nil` lets it answer.
    var intercept: (Stub.Request) -> Stub.Answer? = { _ in nil }
    var headers: [String: String] = [:]

    init(_ repositories: [Repository]) {
        self.repositories = repositories
    }

    func stub() -> Stub {
        Stub { [self] request in answer(request) }
    }

    static func webUrl(project: String, name: String, organization: String = "contoso") -> String {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        func part(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text }
        return "https://dev.azure.com/\(organization)/\(part(project))/_git/\(part(name))"
    }

    // MARK: Answers

    func answer(_ request: Stub.Request) -> Stub.Answer {
        if let answer = intercept(request) { return answer }
        let parts = request.parts
        switch parts.count {
        case 2 where parts[1] == "connectionData": return json(identity())
        case 3 where parts[2] == "repositories": return json(repositoriesAnswer())
        case 4 where parts[3] == "pullrequests": return json(list(project: parts[0], request))
        case 4 where parts[3] == "evaluations": return json(evaluations(request))
        case 7 where parts[5] == "pullrequests": return json(detail(parts[4], Int(parts[6])))
        case 8 where parts[7] == "threads": return json(threads(Int(parts[6])))
        default: return .http(status: 599, body: Data())
        }
    }

    private func json(_ object: Any?) -> Stub.Answer {
        guard let object else { return .http(status: 404, body: Data("{}".utf8)) }
        return .http(headers: headers, body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data())
    }

    private func identity() -> [String: Any] {
        [
            "authenticatedUser": [
                "id": TestIDs.viewerID, "providerDisplayName": viewerName ?? NSNull(),
            ] as [String: Any]
        ]
    }

    private func repositoriesAnswer() -> [String: Any] {
        var values = repositories.map { repository -> [String: Any] in
            var value: [String: Any] = [
                "id": repository.id, "name": repository.name, "isFork": repository.isFork,
                "isDisabled": repository.isDisabled,
            ]
            if let webUrl = repository.webUrl { value["webUrl"] = webUrl }
            if repository.hasProject {
                value["project"] = ["id": repository.projectID, "name": repository.project]
            }
            return value
        }
        values += (0..<malformedRepositories).map { ["id": $0, "name": "malformed"] }
        return ["count": values.count, "value": values]
    }

    private func list(project: String, _ request: Stub.Request) -> Any? {
        let all = repositories.filter { $0.project.lowercased() == project.lowercased() }
        guard !all.isEmpty else { return nil }
        let items = all.flatMap { repository in repository.pullRequests.map { Self.json($0, in: repository) } }
        let top = request.query("$top").flatMap(Int.init) ?? 100
        let skip = min(request.query("$skip").flatMap(Int.init) ?? 0, items.count)
        let page = items[skip..<min(skip + top, items.count)].map { item -> [String: Any] in
            var item = item
            item["description"] = String((item["description"] as? String ?? "").prefix(400))
            if !listCarriesLabels { item["labels"] = nil }
            return item
        }
        return ["count": page.count, "value": Array(page)]
    }

    private func find(_ id: Int?) -> (PullRequest, Repository)? {
        for repository in repositories {
            if let found = repository.pullRequests.first(where: { $0.id == id }) { return (found, repository) }
        }
        return nil
    }

    private func detail(_ repositoryID: String, _ id: Int?) -> Any? {
        guard let (found, repository) = find(id), repository.id == repositoryID else { return nil }
        return Self.json(found, in: repository, isDetail: true)
    }

    private func evaluations(_ request: Stub.Request) -> Any? {
        let id = request.query("artifactId")?.split(separator: "/").last.flatMap { Int($0) }
        guard let (found, _) = find(id) else { return nil }
        return ["count": found.evaluations.count, "value": found.evaluations]
    }

    private func threads(_ id: Int?) -> Any? {
        guard let (found, _) = find(id) else { return nil }
        return ["count": found.threads.count, "value": found.threads]
    }

    // MARK: Building blocks

    static func json(_ pull: PullRequest, in repository: Repository, isDetail: Bool = false) -> [String: Any] {
        var value: [String: Any] = [
            "pullRequestId": pull.id, "title": pull.title, "description": pull.description,
            "sourceRefName": "refs/heads/\(pull.branch)", "isDraft": pull.isDraft,
            "mergeStatus": pull.mergeStatus ?? NSNull(), "creationDate": "2026-11-30T08:15:30.1234567Z",
            "reviewers": pull.reviewers ?? NSNull(),
            "labels": pull.labels.map { ["name": $0] },
            "repository": [
                "id": repository.id, "name": repository.name,
                "project": ["id": repository.projectID, "name": repository.project],
            ] as [String: Any],
        ]
        if let name = pull.author {
            var author: [String: Any] = ["displayName": name]
            if let id = pull.authorID { author["id"] = id }
            value["createdBy"] = author
        } else {
            value["createdBy"] = NSNull()
        }
        if pull.fromFork, isDetail || !pull.forkOnlyInDetail {
            value["forkSource"] = ["repository": ["id": "fork-of-\(repository.id)"]]
        }
        return value
    }

    /// A pull request a person opened for a change of their own: no dependency update.
    static func feature(_ id: Int) -> PullRequest {
        PullRequest(
            id: id, title: "Improve the README", author: "Bob Example", authorID: personID, branch: "docs/readme")
    }

    /// An agent-prepared pull request: the label and the branch of the convention.
    static func agent(_ id: Int, fromFork: Bool = false) -> PullRequest {
        PullRequest(
            id: id, title: "Update all dependencies", author: "Agent Runner", authorID: agentID,
            branch: "maintenance/update-all", labels: ["maintenance-agent"], fromFork: fromFork)
    }

    static func evaluation(_ status: String, type: String) -> [String: Any] {
        ["status": status, "configuration": ["type": ["id": type]]]
    }

    /// A thread with comments; every comment is `(author id, text, type)`.
    static func thread(_ comments: [[String: Any]], deleted: Bool = false) -> [String: Any] {
        ["id": 1, "isDeleted": deleted, "comments": comments]
    }

    static func comment(
        by id: String?, name: String = "Agent Runner", _ text: String, at date: String = "2026-11-30T10:00:00Z",
        type: String = "text", deleted: Bool = false
    ) -> [String: Any] {
        var author: [String: Any] = ["displayName": name]
        if let id { author["id"] = id }
        return [
            "author": author, "content": text, "commentType": type, "isDeleted": deleted, "lastUpdatedDate": date,
        ]
    }

    /// The agent's status comment (agent convention, level 2).
    static func status(_ result: String) -> String {
        "<!-- maintenance-agent:status v1 -->\n```json\n{\"schema\": 1, \"result\": \"\(result)\"}\n```"
    }
}

extension Stub.Request {
    /// The path after the organisation, decoded, in parts.
    var parts: [String] { Array(url.pathComponents.dropFirst(2)) }

    func query(_ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    /// What the request asks for, short: `identity`, `repositories`, `list:<project>`, `detail:<id>`,
    /// `evaluations:<id>`, `threads:<id>`.
    var kind: String {
        switch parts.count {
        case 2: "identity"
        case 3: "repositories"
        case 4 where parts[3] == "pullrequests": "list:\(parts[0])"
        case 4: "evaluations:\(query("artifactId")?.split(separator: "/").last.map(String.init) ?? "")"
        case 7: "detail:\(parts[6])"
        default: "threads:\(parts[6])"
        }
    }

    /// The path as the documentation's URL template spells it.
    var template: String {
        var parts = self.parts
        guard parts.first != "_apis" else { return parts.joined(separator: "/") }
        parts[0] = "{project}"
        if parts.count >= 5 { parts[4] = "{repositoryId}" }
        if parts.count >= 7 { parts[6] = "{pullRequestId}" }
        return parts.joined(separator: "/")
    }
}

extension Stub {
    var kinds: [String] { requests.map(\.kind) }
}

/// Requests run one after the other by default, so that the order of requests is known.
func makeAdapter(
    _ stub: Stub,
    organization: String = "contoso",
    limits: AzureDevOpsAdapter.Limits = AzureDevOpsAdapter.Limits(maxConcurrentRequests: 1),
    clock: TestClock = TestClock(recordingTime)
) -> Refreshing {
    let token = stub.token
    return Refreshing(
        AzureDevOpsAdapter(
            organization: organization, tokenProvider: { token }, session: stub.session, limits: limits,
            now: { clock.now }))
}

/// A repository named in the settings: `owner` is `<organisation>/<project>`.
func extra(_ owner: String, _ name: String, host: String = AzureDevOpsAdapter.host) -> RepositoryRef {
    RepositoryRef(host: host, owner: owner, name: name, webURL: URL(fileURLWithPath: "/"))
}

/// The adapter under test. It keeps the diagnostics of its last successful refresh for the assertions; the
/// adapter itself keeps nothing between refreshes.
actor Refreshing {
    let adapter: AzureDevOpsAdapter
    private var last: RefreshDiagnostics?

    init(_ adapter: AzureDevOpsAdapter) {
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
    func rateLimitStatus() async -> RateLimitStatus? { await adapter.rateLimitStatus() }
}
