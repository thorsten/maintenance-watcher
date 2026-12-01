import Foundation
import MaintenanceCore
import Testing

@Suite("Change detection for notifications (F9)")
struct ChangeDetectorTests {
    /// Runs the lists through the detector one after the other and returns the events of each refresh.
    private func events(
        _ refreshes: [[UpdatePullRequest]],
        enabledKinds: Set<NotificationEvent.Kind> = Set(NotificationEvent.Kind.allCases)
    ) -> [[String]] {
        var ledger = NotificationLedger()
        return refreshes.map { list in
            let result = ChangeDetector.detect(current: list, ledger: ledger, enabledKinds: enabledKinds)
            ledger = result.ledger
            return result.events.map { "\($0.kind.rawValue) #\($0.pullRequest.number)" }
        }
    }

    private let plain = Fixtures.pullRequest(number: 1)
    private let security = Fixtures.pullRequest(number: 2, isSecurity: true)
    private let agent = Fixtures.pullRequest(number: 3, origin: .agent)

    @Test("the first refresh after installation notifies nothing")
    func firstRefresh() {
        let failing = Fixtures.pullRequest(number: 4, ci: .failing)

        #expect(events([[plain, security, agent, failing]]) == [[]])
        #expect(events([[plain, security, agent, failing], [plain, security, agent, failing]]) == [[], []])
    }

    @Test("an empty first refresh still primes the ledger")
    func emptyFirstRefresh() {
        #expect(events([[], [security]]) == [[], ["securityUpdate #2"]])
    }

    @Test("a new security update notifies once")
    func newSecurityUpdate() {
        #expect(events([[plain], [plain, security], [plain, security]]) == [[], ["securityUpdate #2"], []])
    }

    @Test("a known pull request that becomes a security update notifies once")
    func becomesSecurity() {
        let later = Fixtures.pullRequest(number: 1, isSecurity: true)

        #expect(events([[plain], [later], [later]]) == [[], ["securityUpdate #1"], []])
    }

    @Test("a new agent-prepared pull request notifies once")
    func newAgentPullRequest() {
        #expect(events([[plain], [plain, agent], [plain, agent]]) == [[], ["agentPrepared #3"], []])
    }

    @Test("CI changing to failed notifies once, from green or from pending")
    func ciFailed() {
        let green = Fixtures.pullRequest(number: 1, ci: .passing)
        let pending = Fixtures.pullRequest(number: 1, ci: .pending)
        let red = Fixtures.pullRequest(number: 1, ci: .failing)

        #expect(events([[green], [red], [red]]) == [[], ["ciFailed #1"], []])
        #expect(events([[pending], [red]]) == [[], ["ciFailed #1"]])
    }

    @Test("red, green, red again: the second change notifies again")
    func ciFailsAgain() {
        let green = Fixtures.pullRequest(number: 1, ci: .passing)
        let red = Fixtures.pullRequest(number: 1, ci: .failing)

        #expect(events([[green], [red], [green], [red], [red]]) == [[], ["ciFailed #1"], [], ["ciFailed #1"], []])
    }

    @Test("a new pull request that is already red does not notify")
    func newAndAlreadyRed() {
        let red = Fixtures.pullRequest(number: 4, ci: .failing)
        let green = Fixtures.pullRequest(number: 4, ci: .passing)

        #expect(events([[plain], [plain, red], [plain, red]]) == [[], [], []])
        // Once known, a later change counts as usual.
        #expect(events([[plain], [plain, red], [plain, green], [plain, red]]).last == ["ciFailed #4"])
    }

    @Test("CI turning green, pending or absent never notifies")
    func otherCIChanges() {
        let states: [CIStatus] = [.failing, .passing, .pending, .none, .passing]

        let result = events(states.map { [Fixtures.pullRequest(number: 1, ci: $0)] })

        #expect(result == Array(repeating: [], count: states.count))
    }

    @Test("one pull request raises one event per refresh: security before CI before agent")
    func onePerPullRequest() {
        let both = Fixtures.pullRequest(number: 5, origin: .agent, isSecurity: true)
        let known = Fixtures.pullRequest(number: 6, origin: .dependabot, ci: .passing)
        let knownLater = Fixtures.pullRequest(number: 6, origin: .agent, ci: .failing)

        #expect(
            events([[known], [known, both], [knownLater, both], [knownLater, both]]) == [
                [], ["securityUpdate #5"], ["ciFailed #6"], [],
            ])
    }

    @Test("events come in list order")
    func order() {
        let result = events([[], [agent, plain, security]])

        #expect(result == [[], ["securityUpdate #2", "agentPrepared #3"]])
    }

    @Test("a restart does not repeat events: the ledger survives a JSON round trip")
    func restart() throws {
        let red = Fixtures.pullRequest(number: 1, ci: .failing)
        var ledger = ChangeDetector.detect(current: [plain], ledger: NotificationLedger()).ledger
        let before = ChangeDetector.detect(current: [red, security, agent], ledger: ledger)
        #expect(before.events.count == 3)

        ledger = try JSONDecoder().decode(NotificationLedger.self, from: JSONEncoder().encode(before.ledger))

        #expect(ledger == before.ledger)
        #expect(ledger.isPrimed)
        #expect(ChangeDetector.detect(current: [red, security, agent], ledger: ledger).events.isEmpty)
    }

    @Test("the ledger stores identities and states only")
    func ledgerContent() throws {
        let ledger = ChangeDetector.detect(current: [security], ledger: NotificationLedger()).ledger
        let json = try #require(String(data: JSONEncoder().encode(ledger), encoding: .utf8))

        #expect(!json.contains(security.title))
        #expect(!json.contains("example"))
    }

    @Test("a switched-off kind is silent, and switching it on later reports nothing old")
    func switchedOffKind() {
        var ledger = ChangeDetector.detect(current: [], ledger: NotificationLedger()).ledger
        let off = ChangeDetector.detect(current: [security, agent], ledger: ledger, enabledKinds: [.agentPrepared])
        ledger = off.ledger

        #expect(off.events.map(\.kind) == [.agentPrepared])
        #expect(ChangeDetector.detect(current: [security, agent], ledger: ledger).events.isEmpty)
    }

    @Test("a pull request that was closed leaves the ledger")
    func closedPullRequest() {
        let first = ChangeDetector.detect(current: [plain, security], ledger: NotificationLedger()).ledger
        let second = ChangeDetector.detect(current: [plain], ledger: first).ledger

        #expect(second == ChangeDetector.detect(current: [plain], ledger: NotificationLedger()).ledger)
    }

    @Test("a silent pull request is recorded without a notification")
    func silentRecorded() {
        let primed = ChangeDetector.detect(current: [plain], ledger: NotificationLedger()).ledger
        let list = [plain, security]

        let first = ChangeDetector.detect(current: list, ledger: primed, silent: [security.id])
        let second = ChangeDetector.detect(current: list, ledger: first.ledger)

        #expect(first.events.isEmpty)
        #expect(second.events.isEmpty)
    }

    @Test("a silent pull request still notifies when it changes later")
    func silentThenChanges() {
        let primed = ChangeDetector.detect(current: [], ledger: NotificationLedger()).ledger
        let green = Fixtures.pullRequest(number: 5, ci: .passing)
        let red = Fixtures.pullRequest(number: 5, ci: .failing)

        let first = ChangeDetector.detect(current: [green], ledger: primed, silent: [green.id])
        let second = ChangeDetector.detect(current: [red], ledger: first.ledger)

        #expect(first.events.isEmpty)
        #expect(second.events.map(\.kind) == [.ciFailed])
    }
}
