import Foundation
import MaintenanceCore
import Testing

@testable import GitLabAdapter

@Suite("GitLab adapter: paging bounds and failures")
struct FailureTests {
    private typealias Project = FakeGitLab.Project

    private func instance() -> FakeGitLab {
        FakeGitLab([
            Project(path: "alice/app", mergeRequests: [FakeGitLab.mergeRequest(1, in: "alice/app")]),
            Project(path: "alice/web", mergeRequests: [FakeGitLab.mergeRequest(2, in: "alice/web")]),
            Project(path: "zeta/app", mergeRequests: [FakeGitLab.mergeRequest(3, in: "zeta/app")]),
        ])
    }

    /// The number in a cursor of the form `prefix-N`, or 0 for the first page.
    private static func position(_ cursor: Any?, prefix: String) -> Int {
        (cursor as? String).flatMap { Int($0.dropFirst(prefix.count + 1)) } ?? 0
    }

    // MARK: Paging bounds

    @Test("a projects answer that repeats its cursor ends the paging")
    func repeatedProjectsCursor() async throws {
        let gitlab = instance()
        gitlab.intercept = { request in
            guard request.query == Queries.projects else { return nil }
            let node: [String: Any] = [
                "fullPath": "alice/app", "webUrl": FakeGitLab.url("alice/app"), "archived": false, "isForked": false,
            ]
            return FakeGitLab.json([
                "data": ["projects": FakeGitLab.page(nodes: [node], hasNextPage: true, endCursor: "same")]
            ])
        }
        let stub = gitlab.stub()

        let updates = try await makeAdapter(stub).listUpdatePullRequests(in: .default)

        #expect(stub.projectRequests.count == 2)
        // The project came twice and is read once.
        #expect(stub.mergeRequestRequests.map(\.paths) == [["alice/app"]])
        #expect(updates.map(\.number) == [1])
    }

    @Test("projects are read for at most a hundred pages")
    func projectsPageBound() async throws {
        let gitlab = instance()
        gitlab.intercept = { request in
            guard request.query == Queries.projects else { return nil }
            let next = Self.position(request.variables["after"], prefix: "projects") + 1
            return FakeGitLab.json([
                "data": ["projects": FakeGitLab.page(nodes: [], hasNextPage: true, endCursor: "projects-\(next)")]
            ])
        }
        let stub = gitlab.stub()
        let adapter = makeAdapter(stub)

        _ = try await adapter.listUpdatePullRequests(in: .default)

        #expect(stub.projectRequests.count == GitLabAdapter.maxPages)
        #expect(GitLabAdapter.maxPages == 100)
        // The list is cut off there, and the refresh says so instead of looking complete.
        #expect(
            await adapter.refreshDiagnostics()?.partialErrors
                == ["The account has more than 100 pages of projects; the rest was not read."])
    }

    /// An instance whose project `alice/app` always claims another page of merge requests.
    private func endless(repeating: Bool) -> FakeGitLab {
        let gitlab = instance()
        let project = gitlab.projects[0]
        gitlab.intercept = { request in
            guard request.isMergeRequests, request.paths == ["alice/app"] else { return nil }
            let next = Self.position(request.variables["after0"], prefix: "mr") + 1
            let answer = FakeGitLab.project(
                project, mergeRequests: [FakeGitLab.mergeRequest(next, in: "alice/app")], hasNextPage: true,
                endCursor: repeating ? "mr-1" : "mr-\(next)")
            return FakeGitLab.json(["data": ["p0": answer]])
        }
        return gitlab
    }

    @Test("a merge request answer that repeats its cursor ends the paging")
    func repeatedMergeRequestCursor() async throws {
        let stub = endless(repeating: true).stub()
        let limits = GitLabAdapter.Limits(projectsPerRequest: 1, maxConcurrentRequests: 1)

        let updates = try await makeAdapter(stub, limits: limits).listUpdatePullRequests(in: Scope(owners: ["alice"]))

        #expect(stub.mergeRequestRequests.filter { $0.paths == ["alice/app"] }.count == 2)
        #expect(updates.map(\.number) == [1, 2, 2])
    }

    @Test("merge requests of a project are read for at most a hundred pages")
    func mergeRequestPageBound() async throws {
        let stub = endless(repeating: false).stub()
        let limits = GitLabAdapter.Limits(projectsPerRequest: 1, maxConcurrentRequests: 1)

        let adapter = makeAdapter(stub, limits: limits)

        let updates = try await adapter.listUpdatePullRequests(in: Scope(owners: ["alice"]))

        #expect(stub.mergeRequestRequests.filter { $0.paths == ["alice/app"] }.count == GitLabAdapter.maxPages)
        #expect(updates.count { $0.repository.fullName == "alice/app" } == GitLabAdapter.maxPages)
        #expect(
            await adapter.refreshDiagnostics()?.partialErrors
                == ["alice/app has more than 100 pages of merge requests; the rest was not read."])
    }

    // MARK: Complexity

    @Test("a query GitLab refuses as too complex is tried again one project at a time with half the page")
    func tooComplex() async throws {
        let gitlab = instance()
        let refusal = try Fixture.answer("error-complexity")
        gitlab.intercept = { request in request.isMergeRequests && request.paths.count > 1 ? refusal : nil }
        let stub = gitlab.stub()
        let adapter = makeAdapter(stub)

        let updates = try await adapter.listUpdatePullRequests(in: .default)

        #expect(updates.map(\.number) == [1, 2, 3])
        #expect(
            stub.mergeRequestRequests.map(\.paths) == [
                ["alice/app", "alice/web"], ["alice/app"], ["alice/web"], ["zeta/app"],
            ])
        #expect(stub.mergeRequestRequests.map { $0.variables["first"] as? Int } == [2, 1, 1, 2])
        let diagnostics = try #require(await adapter.refreshDiagnostics())
        #expect(diagnostics.partialErrors == ["GitLab refused a query as too complex; smaller requests were used."])
    }

    @Test("a second refusal fails the refresh with the client's error")
    func tooComplexTwice() async throws {
        let gitlab = instance()
        let refusal = try Fixture.answer("error-complexity")
        gitlab.intercept = { request in request.isMergeRequests ? refusal : nil }
        let adapter = makeAdapter(gitlab.stub())

        let error = await adapterError { try await adapter.listUpdatePullRequests(in: .default) }

        #expect(error == .unexpected(GraphQLClient.tooComplexMessage))
        #expect(GraphQLClient.tooComplexMessage == "GitLab refused the query as too complex.")
        #expect(await adapter.refreshDiagnostics() == nil)
    }

    // MARK: Failures

    @Test(
        "a failing merge request request fails the refresh; no partial list is returned",
        arguments: [
            (
                Stub.Answer.http(status: 500, body: Data()),
                AdapterError.unexpected("GitLab answered with HTTP status 500.")
            ),
            (Stub.Answer.failure(.timedOut), AdapterError.network),
            (Stub.Answer.http(status: 401, body: Data()), AdapterError.auth),
        ] as [(Stub.Answer, AdapterError)])
    func failingMergeRequests(answer: Stub.Answer, expected: AdapterError) async throws {
        let gitlab = instance()
        gitlab.intercept = { request in request.isMergeRequests && request.paths == ["zeta/app"] ? answer : nil }
        let adapter = makeAdapter(gitlab.stub())

        let error = await adapterError { try await adapter.listUpdatePullRequests(in: .default) }

        #expect(error == expected)
        #expect(await adapter.refreshDiagnostics() == nil)
    }

    @Test("a token GitLab does not accept fails the refresh as an auth error")
    func unknownAccount() async {
        let gitlab = instance()
        gitlab.user = nil
        let stub = gitlab.stub()

        let error = await adapterError { try await makeAdapter(stub).listUpdatePullRequests(in: .default) }

        #expect(error == .auth)
        #expect(stub.requests.count == 1)
    }
}
