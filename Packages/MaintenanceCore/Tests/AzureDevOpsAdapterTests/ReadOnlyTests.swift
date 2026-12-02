import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

/// The adapter is read-only by construction. These tests fail when that changes.
@Suite("Azure DevOps adapter: read-only")
struct ReadOnlyTests {
    private typealias Fake = FakeAzureDevOps
    private typealias Repo = FakeAzureDevOps.Repository
    private typealias Pull = FakeAzureDevOps.PullRequest

    @Test("a full refresh sends GET requests without a body to dev.azure.com, to known paths only")
    func requestsOfARefresh() async throws {
        var agent = Fake.agent(2)
        agent.threads = [Fake.thread([Fake.comment(by: Fake.agentID, Fake.status("ready"))])]
        var withBuild = Pull(id: 1)
        withBuild.evaluations = [Fake.evaluation("approved", type: TestIDs.buildType)]
        let stub = Fake([
            Repo("app", in: "Web", pullRequests: [withBuild, agent, Fake.feature(3)]),
            Repo("web shop", in: "Fabrikam Shop", pullRequests: [Pull(id: 4)]),
        ]).stub()

        _ = try await makeAdapter(stub).listUpdatePullRequests(in: .default)

        // Identity, repositories, two lists, three update pull requests with two requests each, one threads request.
        #expect(stub.requests.count == 11)
        for request in stub.requests {
            #expect(request.method == "GET")
            #expect(!request.hasBody)
            #expect(request.url.scheme == "https")
            #expect(request.url.host == "dev.azure.com")
            #expect(request.url.path.hasPrefix("/contoso/"))
            #expect(Endpoints.all.contains(request.template), "\(request.template) is not a known endpoint")
        }
        #expect(Set(stub.requests.map(\.template)) == Set(Endpoints.all))
    }

    @Test("every endpoint of the adapter is recorded in docs/AZURE-DEVOPS-REQUESTS.md")
    func documentedEndpoints() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let file = root.appendingPathComponent("docs/AZURE-DEVOPS-REQUESTS.md")
        // The document is not part of the package; a checkout of the package alone has nothing to compare.
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }

        for template in Endpoints.all {
            let documented = text.contains("https://dev.azure.com/{organization}/" + template)
            #expect(documented, "\(template) is undocumented")
        }
    }
}
