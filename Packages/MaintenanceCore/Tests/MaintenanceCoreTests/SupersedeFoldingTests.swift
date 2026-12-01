import MaintenanceCore
import Testing

@Suite("Folding replaced pull requests")
struct SupersedeFoldingTests {
    private func agent(_ number: Int, supersedes: [Int], repository: String = "storefront") -> UpdatePullRequest {
        Fixtures.pullRequest(
            number: number, repository: repository, origin: .agent,
            agent: AgentInfo(result: .ready, supersedes: supersedes))
    }

    @Test("an open pull request that the agent replaces is folded under the agent's one")
    func folds() {
        let agent = agent(10, supersedes: [1, 2, 99])
        let folding = SupersedeFolding([
            Fixtures.pullRequest(number: 1, hoursOld: 3),
            Fixtures.pullRequest(number: 2, hoursOld: 9, origin: .renovate),
            Fixtures.pullRequest(number: 3),
            agent,
        ])

        #expect(folding.pullRequests.map(\.number) == [3, 10])
        // Oldest first, as in the list. Number 99 is closed, as it should be.
        #expect(folding.superseded[agent.id]?.map(\.number) == [2, 1])
        #expect(folding.superseded.count == 1)
    }

    @Test("without a status comment nothing is folded")
    func levelOne() {
        let pullRequests = [Fixtures.pullRequest(number: 1), Fixtures.pullRequest(number: 10, origin: .agent)]
        let folding = SupersedeFolding(pullRequests)

        #expect(folding.pullRequests == pullRequests)
        #expect(folding.superseded.isEmpty)
    }

    @Test("only pull requests of the same repository are folded")
    func sameRepositoryOnly() {
        let folding = SupersedeFolding([
            Fixtures.pullRequest(number: 1, repository: "infra"),
            agent(10, supersedes: [1]),
        ])

        #expect(folding.pullRequests.count == 2)
        #expect(folding.superseded.isEmpty)
    }

    @Test("only bot pull requests are folded: no agent pull request, no other one, not itself")
    func botsOnly() {
        let folding = SupersedeFolding([
            Fixtures.pullRequest(number: 1, origin: .unknown),
            agent(10, supersedes: [1, 10, 11]),
            agent(11, supersedes: []),
        ])

        #expect(folding.pullRequests.map(\.number) == [1, 10, 11])
        #expect(folding.superseded.isEmpty)
    }

    @Test("a pull request named by two agent pull requests is folded once, under the lower number")
    func claimedTwice() {
        let first = agent(10, supersedes: [1])
        let second = agent(12, supersedes: [1, 2])
        let folding = SupersedeFolding([
            second, Fixtures.pullRequest(number: 1), Fixtures.pullRequest(number: 2), first,
        ])

        #expect(folding.pullRequests.map(\.number) == [12, 10])
        #expect(folding.superseded[first.id]?.map(\.number) == [1])
        #expect(folding.superseded[second.id]?.map(\.number) == [2])
    }

    @Test("an agent pull request that replaces an open security update becomes a security update")
    func inheritsSecurity() throws {
        let agent = agent(10, supersedes: [1, 2])
        let folding = SupersedeFolding([
            Fixtures.pullRequest(number: 1, isSecurity: true),
            Fixtures.pullRequest(number: 2),
            agent,
            self.agent(11, supersedes: [3]),
            Fixtures.pullRequest(number: 3),
        ])

        let rows = folding.pullRequests
        #expect(rows.map(\.number) == [10, 11])
        #expect(rows.map(\.isSecurity) == [true, false])
        // Nothing else about the agent pull request changes.
        #expect(rows[0].agent == agent.agent)
        #expect(rows[0].id == agent.id)
    }

    // MARK: In the overview

    @Test("folded pull requests do not count and are not rows")
    func overview() {
        let agent = agent(10, supersedes: [1, 2])
        let overview = PullRequestOverview(pullRequests: [
            Fixtures.pullRequest(number: 1),
            Fixtures.pullRequest(number: 2),
            Fixtures.pullRequest(number: 3),
            agent,
        ])

        #expect(overview.counter == 2)
        #expect(overview.totalCount == 2)
        #expect(overview.pullRequests.map(\.number) == [10, 3])
        #expect(overview.superseded[agent.id]?.count == 2)
        // Notifications still see every open pull request.
        #expect(overview.unfiltered.count == 4)
    }

    @Test("the agent pull request with a replaced security update sorts as a security update")
    func securityFirst() {
        let overview = PullRequestOverview(pullRequests: [
            Fixtures.pullRequest(number: 5, hoursOld: 50, isSecurity: true),
            Fixtures.pullRequest(number: 1, hoursOld: 2, isSecurity: true),
            agent(10, supersedes: [5]),
        ])

        // Both are security updates now; among those the agent's comes first (F4).
        #expect(overview.pullRequests.map(\.number) == [10, 1])
        #expect(overview.pullRequests.map(\.isSecurity) == [true, true])
    }

    @Test("when the agent pull request is ignored, what it replaces is a row again")
    func ignoredAgent() {
        let pullRequests = [
            Fixtures.pullRequest(number: 1, packages: ["left-pad"]),
            Fixtures.pullRequest(
                number: 10, origin: .agent, packages: ["secret-tool"],
                agent: AgentInfo(result: .ready, supersedes: [1])),
        ]
        let overview = PullRequestOverview(pullRequests: pullRequests, ignoring: IgnoreList(packages: ["secret-tool"]))

        #expect(overview.pullRequests.map(\.number) == [1])
        #expect(overview.counter == 1)
        #expect(overview.superseded.isEmpty)
    }

    @Test("an ignored pull request is not shown under the agent's one either")
    func ignoredReplaced() {
        let agent = agent(10, supersedes: [1, 2])
        let overview = PullRequestOverview(
            pullRequests: [
                Fixtures.pullRequest(number: 1, packages: ["left-pad"]),
                Fixtures.pullRequest(number: 2),
                agent,
            ],
            ignoring: IgnoreList(packages: ["left-pad"])
        )

        #expect(overview.superseded[agent.id]?.map(\.number) == [2])
    }

    @Test(
        "only a ready agent pull request folds: what a failed or unfinished one names still waits for review",
        arguments: [AgentInfo.Result.needsAttention, .failed, nil])
    func onlyReadyFolds(result: AgentInfo.Result?) {
        let pullRequests = [
            Fixtures.pullRequest(number: 1),
            Fixtures.pullRequest(number: 2),
            Fixtures.pullRequest(
                number: 10, isDraft: true, origin: .agent, agent: AgentInfo(result: result, supersedes: [1, 2])),
        ]
        let overview = PullRequestOverview(pullRequests: pullRequests)

        #expect(overview.superseded.isEmpty)
        #expect(overview.pullRequests.map(\.number).sorted() == [1, 2, 10])
        #expect(overview.counter == 2)
    }

    // MARK: With a filter

    @Test("the agent pull request stays on screen when the filter matches something it replaces")
    func filterMatchesReplaced() {
        let agent = agent(10, supersedes: [1])
        let pullRequests = [
            Fixtures.pullRequest(number: 1, packages: ["lodash"], ci: .failing),
            Fixtures.pullRequest(number: 3, packages: ["left-pad"]),
            agent,
        ]
        func shown(_ filter: ListFilter) -> [Int] {
            PullRequestOverview(pullRequests: pullRequests, filter: filter).pullRequests.map(\.number).sorted()
        }

        #expect(shown(ListFilter(text: "lodash")) == [10])
        #expect(shown(ListFilter(ciStatuses: [.failing])) == [10])
        #expect(shown(ListFilter(origins: [.dependabot])) == [3, 10])
        #expect(shown(ListFilter(origins: [.agent])) == [10])
        // Nothing of the agent pull request fits, and nothing it replaces.
        #expect(shown(ListFilter(text: "left-pad")) == [3])
        #expect(shown(ListFilter(origins: [.renovate])).isEmpty)
    }

    @Test("attention is about rows: failed CI of a folded pull request does not ask for it, its security mark does")
    func attentionOfFolded() {
        func overview(_ folded: UpdatePullRequest) -> PullRequestOverview {
            PullRequestOverview(pullRequests: [folded, agent(10, supersedes: [1])])
        }

        #expect(!overview(Fixtures.pullRequest(number: 1, ci: .failing)).needsAttention)
        #expect(overview(Fixtures.pullRequest(number: 1, isSecurity: true)).needsAttention)
        // Not folded, so its failed CI is on screen.
        #expect(
            PullRequestOverview(pullRequests: [
                Fixtures.pullRequest(number: 2, ci: .failing), agent(10, supersedes: [1]),
            ])
            .needsAttention)
    }

    @Test("a warning of the agent asks for attention; a ready result does not")
    func attention() {
        func overview(_ result: AgentInfo.Result?) -> PullRequestOverview {
            PullRequestOverview(pullRequests: [
                Fixtures.pullRequest(number: 10, origin: .agent, agent: AgentInfo(result: result))
            ])
        }

        #expect(overview(.needsAttention).needsAttention)
        #expect(overview(.failed).needsAttention)
        #expect(!overview(.ready).needsAttention)
        #expect(!overview(nil).needsAttention)
    }
}
