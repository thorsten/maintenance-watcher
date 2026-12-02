import Foundation

/// The fixed sample list behind `MockAdapter`.
///
/// It covers every origin, update type, CI status and review state, plus a draft, a security update,
/// grouped updates, an agent-prepared pull request and one that cannot be parsed.
/// Owners and repositories are invented. Only the ages depend on `now`.
public enum MockData {
    /// Pull requests of the sample list that count towards the menu bar counter (F5).
    public static let needsReviewCount = 8

    public static func pullRequests(now: Date) -> [UpdatePullRequest] {
        storefront(now: now) + billingAPI(now: now) + docsSite(now: now) + infra(now: now)
    }

    /// A second mock account: two pull requests in `acme/storefront` on `ghe.example.com`, the name the
    /// first account also has on `github.com`. Previews and tests use it; `--mock` stays one account.
    public static func secondAccount(now: Date) -> [UpdatePullRequest] {
        let repository = RepositoryRef(
            host: "ghe.example.com", owner: owner, name: "storefront",
            webURL: url("https://ghe.example.com/\(owner)/storefront"))
        return [
            Sample(
                number: 77, title: "Bump lodash from 4.17.20 to 4.17.21", hoursOld: 8,
                updates: [PackageUpdate(ecosystem: "npm", name: "lodash", from: "4.17.20", to: "4.17.21")],
                updateType: .patch, ci: .passing
            ),
            Sample(
                number: 74, title: "Bump typescript from 5.8.3 to 5.9.3", hoursOld: 40,
                updates: [PackageUpdate(ecosystem: "npm", name: "typescript", from: "5.8.3", to: "5.9.3")],
                updateType: .minor, ci: .failing
            ),
        ].map { $0.pullRequest(in: repository, now: now) }
    }

    /// A second, small list for the states of the agent convention's level 2 that the standard list does
    /// not have: a ready agent pull request with two replaced pull requests that are still open (one of
    /// them a security update), one that needs attention, and one that failed. Previews and tests use
    /// it; `--mock` does not, so the counts of the standard list stay as documented.
    public static func agentStates(now: Date) -> [UpdatePullRequest] {
        let repository = repository("storefront")
        func run(_ result: AgentInfo.Result, hoursAgo: Double, supersedes: [Int], summary: String) -> AgentInfo {
            agentRun(result, finishedAt: now.addingTimeInterval(-hoursAgo * 3600), supersedes, summary)
        }
        return [
            Sample(
                number: 510, title: "Weekly maintenance: 2 updates", hoursOld: 3, author: "maintenance-bot",
                origin: .agent,
                updates: [
                    PackageUpdate(ecosystem: "composer", name: "guzzlehttp/guzzle", from: "7.9.2", to: "7.9.3"),
                    PackageUpdate(ecosystem: "composer", name: "symfony/console", from: "7.3.1", to: "7.3.2"),
                ],
                updateType: .patch, ci: .passing,
                agent: run(.ready, hoursAgo: 3, supersedes: [505, 498], summary: "Merged two updates. All tests pass.")
            ),
            Sample(
                number: 505, title: "Bump guzzlehttp/guzzle from 7.9.2 to 7.9.3", hoursOld: 30,
                updates: [PackageUpdate(ecosystem: "composer", name: "guzzlehttp/guzzle", from: "7.9.2", to: "7.9.3")],
                updateType: .patch, isSecurity: true, ci: .passing
            ),
            Sample(
                number: 498, title: "Bump symfony/console from 7.3.1 to 7.3.2", hoursOld: 52,
                updates: [PackageUpdate(ecosystem: "composer", name: "symfony/console", from: "7.3.1", to: "7.3.2")],
                updateType: .patch, ci: .failing
            ),
            Sample(
                number: 511, title: "Update phpunit/phpunit to 12.0.0", hoursOld: 2, author: "maintenance-bot",
                origin: .agent,
                updates: [PackageUpdate(ecosystem: "composer", name: "phpunit/phpunit", from: "11.5.0", to: "12.0.0")],
                updateType: .major, ci: .failing,
                agent: run(
                    .needsAttention, hoursAgo: 2, supersedes: [507],
                    summary: "Updated PHPUnit; four tests use a removed assertion and still fail.")
            ),
            Sample(
                number: 507, title: "Bump phpunit/phpunit from 11.5.0 to 12.0.0", hoursOld: 20,
                updates: [PackageUpdate(ecosystem: "composer", name: "phpunit/phpunit", from: "11.5.0", to: "12.0.0")],
                updateType: .major, ci: .failing
            ),
            Sample(
                number: 512, title: "Update twig/twig to 3.22.0", hoursOld: 1, author: "maintenance-bot", isDraft: true,
                origin: .agent,
                updates: [PackageUpdate(ecosystem: "composer", name: "twig/twig", from: "3.21.0", to: "3.22.0")],
                updateType: .minor, ci: CIStatus.none,
                agent: run(
                    .failed, hoursAgo: 1, supersedes: [], summary: "The run stopped: composer could not resolve.")
            ),
        ].map { $0.pullRequest(in: repository, now: now) }
    }

    private static func agentRun(
        _ result: AgentInfo.Result, finishedAt: Date, _ supersedes: [Int], _ summary: String
    ) -> AgentInfo {
        AgentInfo(
            result: result, runID: "mock-run-\(result.rawValue)", supersedes: supersedes,
            startedAt: finishedAt.addingTimeInterval(-448), finishedAt: finishedAt, costUSD: 0.42, summary: summary
        )
    }

    private static func storefront(now: Date) -> [UpdatePullRequest] {
        let repository = repository("storefront")
        return [
            Sample(
                number: 412, title: "Bump guzzlehttp/guzzle from 7.9.2 to 7.9.3", hoursOld: 5,
                updates: [PackageUpdate(ecosystem: "composer", name: "guzzlehttp/guzzle", from: "7.9.2", to: "7.9.3")],
                updateType: .patch, isSecurity: true, ci: .passing
            ),
            Sample(
                number: 409, title: "Weekly maintenance: 3 updates", hoursOld: 26, author: "maintenance-bot",
                origin: .agent,
                updates: [
                    PackageUpdate(ecosystem: "composer", name: "symfony/http-kernel", from: "7.3.1", to: "7.3.4"),
                    PackageUpdate(ecosystem: "composer", name: "twig/twig", from: "3.21.0", to: "3.22.0"),
                    PackageUpdate(ecosystem: "npm", name: "typescript", from: "5.9.2", to: "5.9.3"),
                ],
                updateType: .minor, ci: .passing,
                agent: AgentInfo(
                    result: .ready, runID: "mock-run", startedAt: now.addingTimeInterval(-26 * 3600 - 448),
                    finishedAt: now.addingTimeInterval(-26 * 3600), costUSD: 0.42,
                    summary: "Merged three updates and fixed one test."
                )
            ),
            Sample(
                number: 405, title: "Bump symfony/console from 7.3.1 to 7.3.2", hoursOld: 48,
                updates: [PackageUpdate(ecosystem: "composer", name: "symfony/console", from: "7.3.1", to: "7.3.2")],
                updateType: .patch, ci: .passing
            ),
            Sample(
                number: 398, title: "Bump phpunit/phpunit from 11.5.0 to 12.0.0", hoursOld: 216,
                updates: [PackageUpdate(ecosystem: "composer", name: "phpunit/phpunit", from: "11.5.0", to: "12.0.0")],
                updateType: .major, ci: .failing
            ),
        ].map { $0.pullRequest(in: repository, now: now) }
    }

    private static func billingAPI(now: Date) -> [UpdatePullRequest] {
        let repository = repository("billing-api")
        return [
            Sample(
                number: 88, title: "Update dependency vapor to v4.111.0", hoursOld: 72, author: "renovate[bot]",
                origin: .renovate,
                updates: [PackageUpdate(ecosystem: "swift", name: "vapor", from: "4.110.0", to: "4.111.0")],
                updateType: .minor, ci: .pending
            ),
            Sample(
                number: 85, title: "Update node Docker digest to 3f1c9ab", hoursOld: 288, author: "renovate[bot]",
                origin: .renovate,
                updates: [PackageUpdate(ecosystem: "docker", name: "node", from: "a81b2c4", to: "3f1c9ab")],
                updateType: .digest, ci: CIStatus.none
            ),
            Sample(
                number: 83, title: "Bump actions/checkout from 6 to 7", hoursOld: 96,
                updates: [PackageUpdate(ecosystem: "github-actions", name: "actions/checkout", from: "6", to: "7")],
                updateType: .major, ci: .passing, review: .approved
            ),
        ].map { $0.pullRequest(in: repository, now: now) }
    }

    private static func docsSite(now: Date) -> [UpdatePullRequest] {
        let repository = repository("docs-site")
        return [
            Sample(
                number: 31, title: "Bump vite from 7.1.0 to 7.2.0", hoursOld: 1, isDraft: true,
                updates: [PackageUpdate(ecosystem: "npm", name: "vite", from: "7.1.0", to: "7.2.0")],
                updateType: .minor, ci: .pending
            ),
            Sample(
                number: 27, title: "Update dependencies", hoursOld: 720, author: "mona", origin: .unknown,
                updates: [], updateType: .unknown, ci: CIStatus.none, review: .changesRequested,
                mergeable: .conflicting
            ),
        ].map { $0.pullRequest(in: repository, now: now) }
    }

    private static func infra(now: Date) -> [UpdatePullRequest] {
        let repository = repository("infra")
        return [
            Sample(
                number: 150, title: "Bump the eslint group with 4 updates", hoursOld: 144,
                updates: [
                    PackageUpdate(ecosystem: "npm", name: "eslint", from: "9.30.0", to: "9.34.0"),
                    PackageUpdate(ecosystem: "npm", name: "@eslint/js", from: "9.30.0", to: "9.34.0"),
                    PackageUpdate(ecosystem: "npm", name: "eslint-plugin-import", from: "2.31.0", to: "2.32.0"),
                    PackageUpdate(ecosystem: "npm", name: "globals", from: "16.2.0", to: "16.3.0"),
                ],
                updateType: .minor, ci: .failing, review: ReviewState.none
            )
        ].map { $0.pullRequest(in: repository, now: now) }
    }

    private static let host = "github.com"
    private static let owner = "acme"

    private static func repository(_ name: String) -> RepositoryRef {
        RepositoryRef(host: host, owner: owner, name: name, webURL: url("https://\(host)/\(owner)/\(name)"))
    }

    private static func url(_ string: String) -> URL {
        guard let url = URL(string: string) else {
            preconditionFailure("Mock data contains an invalid URL: \(string)")
        }
        return url
    }

    /// The fields that vary between samples; everything else is derived.
    private struct Sample {
        var number: Int
        var title: String
        var hoursOld: Double
        var author = "dependabot[bot]"
        var isDraft = false
        var origin = Origin.dependabot
        var updates: [PackageUpdate]
        var updateType: UpdateType
        var isSecurity = false
        var ci: CIStatus
        var review = ReviewState.reviewRequired
        var mergeable = Mergeable.clean
        var agent: AgentInfo?
        var platform = Platform.gitHub

        func pullRequest(in repository: RepositoryRef, now: Date) -> UpdatePullRequest {
            let createdAt = now.addingTimeInterval(-hoursOld * 3600)
            return UpdatePullRequest(
                id: PullRequestID(platform: platform, repository: repository, number: number),
                repository: repository,
                number: number,
                title: title,
                webURL: MockData.url("\(repository.webURL.absoluteString)/\(platform.mockRequestPath)/\(number)"),
                author: author,
                createdAt: createdAt,
                updatedAt: createdAt,
                isDraft: isDraft,
                origin: origin,
                updates: updates,
                updateType: updateType,
                isSecurity: isSecurity,
                ci: ci,
                review: review,
                mergeable: mergeable,
                agent: agent
            )
        }
    }
}

extension MockData {
    /// A GitLab account on `gitlab.example.com`: merge requests that Renovate opened, three of them in
    /// `platform/tools/cli`, a project in the nested group `platform/tools`. Previews and tests use it.
    public static func gitLabAccount(now: Date) -> [UpdatePullRequest] {
        let host = "gitlab.example.com"
        func project(_ owner: String, _ name: String) -> RepositoryRef {
            RepositoryRef(host: host, owner: owner, name: name, webURL: url("https://\(host)/\(owner)/\(name)"))
        }
        func request(_ number: Int, _ title: String, hoursOld: Double, _ update: PackageUpdate, ci: CIStatus) -> Sample
        {
            Sample(
                number: number, title: title, hoursOld: hoursOld, author: "renovate-bot", origin: .renovate,
                updates: [update], updateType: .minor, ci: ci, platform: .gitLab)
        }
        let cli = project("platform/tools", "cli")
        let shop = project("acme", "shop")
        return [
            request(
                31, "Update dependency cobra to v1.9.1", hoursOld: 6,
                PackageUpdate(ecosystem: "go", name: "github.com/spf13/cobra", from: "1.8.1", to: "1.9.1"),
                ci: .passing),
            request(
                29, "Update module golang.org/x/sys to v0.30.0", hoursOld: 50,
                PackageUpdate(ecosystem: "go", name: "golang.org/x/sys", from: "0.29.0", to: "0.30.0"),
                ci: .failing),
            request(
                27, "Update golang Docker tag to v1.24", hoursOld: 120,
                PackageUpdate(ecosystem: "docker", name: "golang", from: "1.23", to: "1.24"),
                ci: .pending),
        ].map { $0.pullRequest(in: cli, now: now) }
            + [
                request(
                    112, "Update dependency vite to v7.2.0", hoursOld: 30,
                    PackageUpdate(ecosystem: "npm", name: "vite", from: "7.1.0", to: "7.2.0"),
                    ci: .passing)
            ].map { $0.pullRequest(in: shop, now: now) }
    }
}

extension MockData {
    /// An Azure DevOps account in the organisation `contoso`: the project `My Project` with one pull request
    /// that Renovate opened and one that the maintenance agent prepared and whose run failed. Plain domain
    /// values only. Previews and tests use it.
    public static func azureDevOpsAccount(now: Date) -> [UpdatePullRequest] {
        let host = "dev.azure.com"
        let repository = RepositoryRef(
            host: host, owner: "contoso/My Project", name: "web",
            webURL: url("https://\(host)/contoso/My%20Project/_git/web"))
        return [
            Sample(
                number: 214, title: "Update dependency vite to v7.2.0", hoursOld: 9, author: "Renovate Bot",
                origin: .renovate,
                updates: [PackageUpdate(ecosystem: "npm", name: "vite", from: "7.1.0", to: "7.2.0")],
                updateType: .minor, ci: .passing, platform: .azureDevOps),
            Sample(
                number: 217, title: "Weekly maintenance: 1 update", hoursOld: 2, author: "maintenance-bot",
                origin: .agent,
                updates: [PackageUpdate(ecosystem: "npm", name: "typescript", from: "5.8.3", to: "5.9.3")],
                updateType: .minor, ci: .failing,
                agent: agentRun(
                    .failed, finishedAt: now.addingTimeInterval(-2 * 3600), [],
                    "The run stopped: the lock file could not be updated."),
                platform: .azureDevOps),
        ].map { $0.pullRequest(in: repository, now: now) }
    }
}

extension Platform {
    /// The path segment that sample pull request addresses use before the number.
    fileprivate var mockRequestPath: String {
        switch self {
        case .gitHub: "pull"
        case .gitLab: "-/merge_requests"
        case .azureDevOps: "pullrequest"
        }
    }
}
