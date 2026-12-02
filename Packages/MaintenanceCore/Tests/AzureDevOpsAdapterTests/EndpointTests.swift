import Foundation
import Testing

@testable import AzureDevOpsAdapter

@Suite("Azure DevOps adapter: endpoints")
struct EndpointTests {
    private func items(_ endpoint: Endpoint) -> [String: String] {
        Dictionary(uniqueKeysWithValues: endpoint.query.map { ($0.name, $0.value ?? "") })
    }

    @Test("identity")
    func identity() {
        let endpoint = Endpoints.identity()
        #expect(endpoint.path == ["_apis", "connectionData"])
        #expect(items(endpoint) == ["api-version": "7.1-preview.1"])
    }

    @Test("repositories")
    func repositories() {
        let endpoint = Endpoints.repositories()
        #expect(endpoint.path == ["_apis", "git", "repositories"])
        #expect(items(endpoint) == ["api-version": "7.1"])
    }

    @Test("pull requests of a project: active only, paged")
    func pullRequests() {
        let endpoint = Endpoints.pullRequests(project: "Fabrikam Shop", top: 50, skip: 100)
        #expect(endpoint.path == ["Fabrikam Shop", "_apis", "git", "pullrequests"])
        #expect(
            items(endpoint) == ["searchCriteria.status": "active", "$top": "50", "$skip": "100", "api-version": "7.1"])
    }

    @Test("a single pull request")
    func pullRequest() {
        let endpoint = Endpoints.pullRequest(project: "Fabrikam Shop", repositoryID: "repo-1", id: 7)
        #expect(endpoint.path == ["Fabrikam Shop", "_apis", "git", "repositories", "repo-1", "pullrequests", "7"])
        #expect(items(endpoint) == ["api-version": "7.1"])
    }

    @Test("policy evaluations carry the artifact id of the review")
    func policyEvaluations() {
        let endpoint = Endpoints.policyEvaluations(projectID: "bbbb-1", pullRequestID: 7)
        #expect(endpoint.path == ["bbbb-1", "_apis", "policy", "evaluations"])
        #expect(
            items(endpoint) == [
                "artifactId": "vstfs:///CodeReview/CodeReviewId/bbbb-1/7", "api-version": "7.1-preview.1",
            ])
    }

    @Test("threads")
    func threads() {
        let endpoint = Endpoints.threads(project: "Fabrikam Shop", repositoryID: "repo-1", id: 7)
        #expect(
            endpoint.path == [
                "Fabrikam Shop", "_apis", "git", "repositories", "repo-1", "pullRequests", "7", "threads",
            ])
        #expect(items(endpoint) == ["api-version": "7.1"])
    }

    @Test("every endpoint has an api-version")
    func apiVersion() {
        let all = [
            Endpoints.identity(), Endpoints.repositories(), Endpoints.pullRequests(project: "p", top: 1, skip: 0),
            Endpoints.pullRequest(project: "p", repositoryID: "r", id: 1),
            Endpoints.policyEvaluations(projectID: "p", pullRequestID: 1),
            Endpoints.threads(project: "p", repositoryID: "r", id: 1),
        ]
        for endpoint in all {
            #expect(endpoint.query.contains { $0.name == "api-version" })
        }
    }

    @Test("the path templates, as the documentation spells them")
    func templates() {
        #expect(
            Endpoints.all == [
                "_apis/connectionData",
                "_apis/git/repositories",
                "{project}/_apis/git/pullrequests",
                "{project}/_apis/git/repositories/{repositoryId}/pullrequests/{pullRequestId}",
                "{project}/_apis/policy/evaluations",
                "{project}/_apis/git/repositories/{repositoryId}/pullRequests/{pullRequestId}/threads",
            ])
    }
}

@Suite("Azure DevOps adapter: responses")
struct ResponseTests {
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(AzureDate.decode)
        return decoder
    }

    private func envelope<Item: Decodable & Sendable>(_ name: String, as type: Item.Type) throws -> [Item] {
        try decoder().decode(ListEnvelope<Item>.self, from: Fixture.data(name)).value.compactMap(\.value)
    }

    @Test("connection data")
    func connectionData() throws {
        let data = try decoder().decode(ConnectionData.self, from: Fixture.data("connection-data"))
        #expect(data.authenticatedUser.id == "11111111-2222-3333-4444-555555555555")
        #expect(data.authenticatedUser.providerDisplayName == "Ada Fabrikam")
    }

    @Test("a malformed repository is dropped, the others stay")
    func repositories() throws {
        let repositories = try envelope("repositories", as: Repository.self)
        #expect(repositories.map(\.name) == ["web-shop", "no-optional-fields", "old-fork"])
        #expect(repositories[1].isFork == nil)
        #expect(repositories[1].webUrl == nil)
        #expect(repositories[2].isDisabled == true)
        #expect(repositories[0].project == Project(id: "bbbbbbbb-0000-0000-0000-000000000001", name: "Fabrikam Shop"))
    }

    @Test("a malformed pull request is dropped, dates with and without fractions decode")
    func pullRequests() throws {
        let pullRequests = try envelope("pull-requests", as: PullRequest.self)
        #expect(pullRequests.map(\.pullRequestId) == [7, 8])
        #expect(pullRequests[0].creationDate > Date(timeIntervalSince1970: 1_700_000_000))
        #expect(pullRequests[1].creationDate == Date(timeIntervalSince1970: 1_796_119_200))
        #expect(pullRequests[0].labels == nil)
        #expect(pullRequests[1].labels?.map(\.name) == ["dependencies"])
        #expect(pullRequests[1].forkSource?.repository?.id == "aaaaaaaa-0000-0000-0000-0000000000ff")
        #expect(pullRequests[0].reviewers?.first?.vote == 10)
    }

    @Test("a single pull request")
    func pullRequest() throws {
        let pullRequest = try decoder().decode(PullRequest.self, from: Fixture.data("pull-request"))
        #expect(pullRequest.description?.hasSuffix("not truncated.") == true)
        #expect(pullRequest.labels?.map(\.name) == ["renovate"])
    }

    @Test("a malformed policy record is dropped; the type id is read from the configuration")
    func policyEvaluations() throws {
        let records = try envelope("policy-evaluations", as: PolicyEvaluation.self)
        #expect(records.map(\.status) == ["approved", "queued"])
        #expect(
            records.map(\.typeID) == ["0609b952-1397-4640-95ec-e00a01b2c241", "FA4E907D-C16B-4A4C-9DFA-4906E5D171DD"])
    }

    @Test("a malformed thread is dropped")
    func threads() throws {
        let threads = try envelope("threads", as: CommentThread.self)
        #expect(threads.count == 2)
        #expect(threads[0].comments?.count == 2)
        #expect(threads[0].comments?[0].lastUpdatedDate == Date(timeIntervalSince1970: 1_796_117_400.25))
        #expect(threads[0].comments?[1].content == nil)
    }

    @Test("a date that is no ISO 8601 date fails the item, not the list")
    func badDate() throws {
        let json = #"{"value":[{"pullRequestId":1,"title":"a","creationDate":"yesterday"}]}"#
        let list = try decoder().decode(ListEnvelope<PullRequest>.self, from: Data(json.utf8))
        #expect(list.value.count == 1)
        #expect(list.value[0].value == nil)
    }
}
