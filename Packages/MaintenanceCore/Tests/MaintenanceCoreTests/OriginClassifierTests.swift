import MaintenanceCore
import Testing

@Suite("Classification rules")
struct OriginClassifierTests {
    struct Case: CustomTestStringConvertible, Sendable {
        var testDescription: String
        var author = "mona"
        var headBranch = "feature/x"
        var labels: [String] = []
        var expected: Origin?
    }

    static let cases: [Case] = [
        Case(testDescription: "feature pull request", expected: nil),
        Case(testDescription: "Dependabot author (REST login)", author: "dependabot[bot]", expected: .dependabot),
        Case(testDescription: "Dependabot author (GraphQL login)", author: "dependabot", expected: .dependabot),
        Case(
            testDescription: "Dependabot branch", headBranch: "dependabot/npm_and_yarn/vite-7.2.0",
            expected: .dependabot),
        Case(testDescription: "Renovate author", author: "renovate[bot]", expected: .renovate),
        Case(testDescription: "Renovate branch", headBranch: "renovate/vite-8.x", expected: .renovate),
        Case(testDescription: "self-hosted Renovate account", author: "Acme-Renovate[bot]", expected: .renovate),
        Case(testDescription: "dependencies label", labels: ["dependencies"], expected: .unknown),
        Case(testDescription: "dependencies label, other case", labels: ["Dependencies"], expected: .unknown),
        Case(testDescription: "agent label", labels: ["maintenance-agent"], expected: .agent),
        Case(testDescription: "agent branch", headBranch: "maintenance/2026-11-30", expected: .agent),
        Case(
            testDescription: "agent label wins over Dependabot author",
            author: "dependabot[bot]", labels: ["maintenance-agent"], expected: .agent
        ),
        Case(
            testDescription: "Dependabot wins over Renovate branch",
            author: "dependabot[bot]", headBranch: "renovate/x", expected: .dependabot
        ),
        Case(
            testDescription: "Renovate wins over dependencies label",
            author: "renovate[bot]", labels: ["dependencies"], expected: .renovate
        ),
        Case(testDescription: "a user named like the bot prefix", author: "dependabot-fan", expected: nil),
        Case(
            testDescription: "branch that only contains a prefix", headBranch: "fix/dependabot/config", expected: nil),
    ]

    @Test("first matching rule sets the origin", arguments: cases)
    func origin(_ testCase: Case) {
        let snapshot = Fixtures.snapshot(
            author: testCase.author, headBranch: testCase.headBranch, labels: testCase.labels
        )
        let rules = ClassificationRules(renovateAccounts: ["acme-renovate[bot]"])

        #expect(OriginClassifier.origin(of: snapshot, rules: rules) == testCase.expected)
    }

    /// Anyone can open a pull request from a fork and name its branch as they like, so a branch from a fork
    /// proves nothing. The author and the labels are the platform's and the repository's.
    static let forkCases: [Case] = [
        Case(testDescription: "Dependabot branch from a fork", headBranch: "dependabot/npm_and_yarn/x", expected: nil),
        Case(testDescription: "Renovate branch from a fork", headBranch: "renovate/vite-8.x", expected: nil),
        Case(testDescription: "agent branch from a fork", headBranch: "maintenance/2026-11-30", expected: nil),
        Case(
            testDescription: "Dependabot author, branch from a fork", author: "dependabot[bot]",
            headBranch: "dependabot/npm_and_yarn/x", expected: .dependabot),
        Case(
            testDescription: "Renovate author with its fork mode", author: "renovate[bot]",
            headBranch: "renovate/vite-8.x", expected: .renovate),
        Case(
            testDescription: "agent label on a pull request from a fork", headBranch: "maintenance/x",
            labels: ["maintenance-agent"], expected: .agent),
        Case(
            testDescription: "dependencies label on a pull request from a fork", headBranch: "renovate/x",
            labels: ["dependencies"], expected: .unknown),
    ]

    @Test("a branch name from a fork sets no origin", arguments: forkCases)
    func originFromFork(_ testCase: Case) {
        var snapshot = Fixtures.snapshot(
            author: testCase.author, headBranch: testCase.headBranch, labels: testCase.labels
        )
        snapshot.isFromFork = true

        #expect(OriginClassifier.origin(of: snapshot) == testCase.expected)
        #expect(
            OriginClassifier.origin(
                author: testCase.author, headBranch: testCase.headBranch, labels: testCase.labels,
                title: snapshot.title, isFromFork: true) == testCase.expected)
    }

    @Test("Renovate's onboarding pull request from a fork is judged by its author")
    func renovateOnboardingFromFork() {
        var fromBot = Fixtures.snapshot(
            title: "Configure Renovate", author: "renovate[bot]", headBranch: "renovate/configure")
        fromBot.isFromFork = true
        var fromAnyone = Fixtures.snapshot(title: "Update x to 2 [security]", headBranch: "renovate/configure")
        fromAnyone.isFromFork = true

        #expect(OriginClassifier.origin(of: fromBot) == nil)
        #expect(OriginClassifier.origin(of: fromAnyone) == nil)
    }

    @Test("Renovate's onboarding pull request is not a dependency update")
    func renovateOnboarding() {
        let byBranch = Fixtures.snapshot(
            title: "Configure Renovate", author: "renovate[bot]", headBranch: "renovate/configure"
        )
        let byTitle = Fixtures.snapshot(
            title: "chore: Configure Renovate", author: "renovate", headBranch: "renovate/setup",
            labels: ["dependencies"]
        )
        let marked = Fixtures.snapshot(
            title: "Configure Renovate", author: "renovate[bot]", headBranch: "renovate/configure",
            labels: ["maintenance-agent"]
        )
        let person = Fixtures.snapshot(title: "Configure Renovate", labels: ["dependencies"])

        #expect(OriginClassifier.origin(of: byBranch) == nil)
        #expect(OriginClassifier.origin(of: byTitle) == nil)
        // The agent marking still wins, and a person's pull request is judged by its label alone.
        #expect(OriginClassifier.origin(of: marked) == .agent)
        #expect(OriginClassifier.origin(of: person) == .unknown)
    }

    @Test("agent label and branch prefix are configurable")
    func configurableAgentMarking() {
        let rules = ClassificationRules(agentLabel: "bot-prepared", agentBranchPrefix: "upkeep/")

        #expect(OriginClassifier.origin(of: Fixtures.snapshot(labels: ["bot-prepared"]), rules: rules) == .agent)
        #expect(OriginClassifier.origin(of: Fixtures.snapshot(headBranch: "upkeep/week-48"), rules: rules) == .agent)
        #expect(OriginClassifier.origin(of: Fixtures.snapshot(labels: ["maintenance-agent"]), rules: rules) == nil)
    }

    @Test("an empty label or prefix in the settings matches nothing")
    func emptySettingsMatchNothing() {
        let rules = ClassificationRules(
            agentLabel: "", agentBranchPrefix: "", renovateAccounts: [""], dependenciesLabel: "")

        #expect(OriginClassifier.origin(of: Fixtures.snapshot(author: "", labels: [""]), rules: rules) == nil)
    }
}
