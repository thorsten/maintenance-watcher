import AppKit
import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("Display text")
struct DisplayTextTests {
    private let list = MockData.pullRequests(now: Date(timeIntervalSince1970: 1_796_000_000))
    private let english = Strings(language: .en)
    private let german = Strings(language: .de)

    private func summary(_ number: Int, german useGerman: Bool = false) -> String? {
        list.first { $0.number == number }?.summary(useGerman ? german : english)
    }

    @Test("a single update shows package and version change")
    func singleUpdate() {
        #expect(summary(405) == "symfony/console 7.3.1 → 7.3.2")
    }

    @Test("a grouped update shows the number of packages")
    func groupedUpdate() {
        #expect(summary(150) == "4 packages")
        #expect(summary(150, german: true) == "4 Pakete")
    }

    @Test("an unparsed pull request falls back to its title")
    func unparsed() {
        #expect(summary(27) == "Update dependencies")
        #expect(summary(27, german: true) == "Update dependencies")
    }

    @Test("the agent's warning has words; a ready result and no result have none")
    func agentWarning() {
        #expect(AgentInfo(result: .needsAttention).warningKey.map { english($0) } == "needs attention")
        #expect(AgentInfo(result: .failed).warningKey.map { german($0) } == "Agent fehlgeschlagen")
        #expect(AgentInfo(result: .ready).warningKey == nil)
        #expect(AgentInfo().warningKey == nil)
    }

    /// Seconds, and the text in English and German.
    static let durations: [(seconds: Double, texts: [String])] = [
        (0, ["0 s", "0 s"]), (45, ["45 s", "45 s"]), (448, ["7 min", "7 Min."]), (3599, ["59 min", "59 Min."]),
        (3900, ["1 h 5 min", "1 Std. 5 Min."]),
    ]

    @Test("the duration of a run is short and readable", arguments: durations)
    func runDuration(seconds: Double, texts: [String]) {
        let start = Date(timeIntervalSince1970: 1_796_000_000)
        let info = AgentInfo(result: .ready, startedAt: start, finishedAt: start.addingTimeInterval(seconds))

        #expect([info.durationText(english), info.durationText(german)] == texts)
    }

    @Test("without both times there is no duration, and without a cost no cost")
    func missingAgentValues() {
        #expect(AgentInfo(result: .ready).durationText(english) == nil)
        #expect(AgentInfo(result: .ready).costText == nil)
        #expect(!AgentInfo(result: .ready).hasDetails)
        #expect(AgentInfo(result: .ready, summary: "Done.").hasDetails)
    }

    @Test("the cost is shown as the agent gave it, in dollars, whatever the system's region")
    func cost() {
        #expect(AgentInfo(costUSD: 0.42).costText == "$0.42")
        #expect(AgentInfo(costUSD: 12).costText == "$12.00")
        #expect(AgentInfo(costUSD: 0.005).costText == "$0.01" || AgentInfo(costUSD: 0.005).costText == "$0.00")
    }

    @Test("a package line shows whatever versions are known")
    func packageSummary() {
        #expect(PackageUpdate(ecosystem: nil, name: "vite", from: "7.1.0", to: "7.2.0").summary == "vite 7.1.0 → 7.2.0")
        #expect(PackageUpdate(ecosystem: nil, name: "vite", from: nil, to: "7.2.0").summary == "vite → 7.2.0")
        #expect(PackageUpdate(ecosystem: nil, name: "vite", from: nil, to: nil).summary == "vite")
    }

    static let ages: [(hours: Double, expected: String)] = [
        (0, "0m"), (0.7, "42m"), (1, "1h"), (47, "47h"), (48, "2d"), (13 * 24, "13d"), (14 * 24, "2w"),
        (8 * 7 * 24, "8w"), (90 * 24, "3mo"), (-5, "0m"),
    ]

    @Test("the age is short and readable", arguments: ages)
    func age(hours: Double, expected: String) throws {
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        // The first mock pull request is five hours older than the clock its list was built with.
        let listClock = now.addingTimeInterval((5 - hours) * 3600)
        let pullRequest = try #require(MockData.pullRequests(now: listClock).first)

        #expect(pullRequest.age(now: now) == expected)
    }

    struct RefreshAgeCase: Sendable {
        var seconds: Int
        var english: String
        var german: String
    }

    static let refreshAges: [RefreshAgeCase] = [
        RefreshAgeCase(seconds: 0, english: "just now", german: "gerade eben"),
        RefreshAgeCase(seconds: 59, english: "just now", german: "gerade eben"),
        RefreshAgeCase(seconds: 60, english: "1 min ago", german: "vor 1 Min."),
        RefreshAgeCase(seconds: 3599, english: "59 min ago", german: "vor 59 Min."),
        RefreshAgeCase(seconds: 3600, english: "1 h ago", german: "vor 1 Std."),
        RefreshAgeCase(seconds: 47 * 3600, english: "47 h ago", german: "vor 47 Std."),
        RefreshAgeCase(seconds: 48 * 3600, english: "2 d ago", german: "vor 2 Tg."),
        RefreshAgeCase(seconds: -30, english: "just now", german: "gerade eben"),
    ]

    @Test("the age of the list reads naturally in both languages", arguments: refreshAges)
    func refreshAge(_ testCase: RefreshAgeCase) {
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let date = now.addingTimeInterval(TimeInterval(-testCase.seconds))

        #expect(RefreshAge.text(since: date, now: now, strings: english) == testCase.english)
        #expect(RefreshAge.text(since: date, now: now, strings: german) == testCase.german)
    }

    @Test("the failure line names the account, the error and the time of its list")
    func failureLine() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        let now = Date(timeIntervalSince1970: 1_796_000_000)  // 2026-11-30 00:53 UTC
        let name = "github.example.com (work)"
        let today = now.addingTimeInterval(-30 * 60)  // 00:23
        let older = now.addingTimeInterval(-3 * 24 * 3600)
        func failure(_ from: Date?) -> AccountsOverview.Failure {
            AccountsOverview.Failure(account: AccountID("work"), error: .network, listFrom: from)
        }

        #expect(
            failure(today).line(name: name, strings: english, now: now, timeZone: zone)
                == "github.example.com (work): The hosting platform cannot be reached. – list from 00:23")
        #expect(
            failure(today).line(name: name, strings: german, now: now, timeZone: zone)
                == "github.example.com (work): Die Hosting-Plattform ist nicht erreichbar. – Liste von 00:23")
        #expect(
            failure(older).line(name: name, strings: english, now: now, timeZone: zone)
                == "github.example.com (work): The hosting platform cannot be reached. – list from 3 d ago")
        #expect(
            failure(nil).line(name: name, strings: english, now: now, timeZone: zone)
                == "github.example.com (work): The hosting platform cannot be reached. – no list yet")
        #expect(
            failure(nil).line(name: name, strings: german, now: now, timeZone: zone)
                == "github.example.com (work): Die Hosting-Plattform ist nicht erreichbar. – noch keine Liste")
    }

    @Test("the menu bar item: counter hidden at zero, and a label that names every state")
    func statusItemAppearance() {
        #expect(StatusItemAppearance(status: .normal, counter: 0).title.isEmpty)
        #expect(StatusItemAppearance(status: .normal, counter: 7).title == "7")
        #expect(
            StatusItemAppearance(status: .normal, counter: 7).accessibilityLabel == "Maintenance Watcher, 7 to review")
        #expect(StatusItemAppearance(status: .normal, counter: 0).accessibilityLabel == "Maintenance Watcher")
        let inGerman = StatusItemAppearance(status: .attention, counter: 7, strings: german)
        #expect(inGerman.accessibilityLabel == "Maintenance Watcher, 7 zu prüfen, braucht Aufmerksamkeit")

        let states: [MenuBarStatus] = [.normal, .attention, .error, .refreshing]
        let appearances = states.map { StatusItemAppearance(status: $0, counter: 3) }
        // A variant shape per state, never colour.
        #expect(Set(appearances.map(\.imageName)).count == 4)
        // Every variant exists in the app's asset catalogue.
        #expect(appearances.allSatisfy { NSImage(named: $0.imageName) != nil })
        #expect(Set(appearances.map(\.accessibilityLabel)).count == 4)
        #expect(appearances.allSatisfy { $0.title == "3" })
    }

    @Test("every state has its own symbol and wording, so colour is never the only signal")
    func statesAreDistinguishable() {
        #expect(Set(CIStatus.allCases.map(\.symbolName)).count == CIStatus.allCases.count)
        for strings in [english, german] {
            #expect(Set(CIStatus.allCases.map { strings($0.key) }).count == CIStatus.allCases.count)
            #expect(Set(UpdateType.allCases.map { strings($0.key) }).count == UpdateType.allCases.count)
            #expect(Set(Origin.allCases.map { strings($0.key) }).count == Origin.allCases.count)
        }
        let results: [DiagnosticCheck.Result] = [.pass, .fail, .info]
        #expect(Set(results.map(\.symbolName)).count == 3)
    }

    @Test("errors read as one clear line in both languages")
    func errorMessages() {
        #expect(AdapterError.network.message(english) == "The hosting platform cannot be reached.")
        #expect(AdapterError.network.message(german) == "Die Hosting-Plattform ist nicht erreichbar.")
        #expect(AdapterError.auth.message(german).contains("gh auth login"))
        // A message from the platform is shown as it came.
        #expect(AdapterError.unexpected("GitHub answered with HTTP status 418.").message(german).contains("418"))
    }

    @Test("an account without the GitHub CLI is told to save a token, not to run gh")
    func tokenAuthMessage() {
        #expect(
            AdapterError.auth.message(english, usesCLI: false)
                == "No valid token. Save a token in Settings > Accounts, then refresh.")
        #expect(
            AdapterError.auth.message(german, usesCLI: false)
                == "Kein gültiger Token. Speichere einen Token unter Einstellungen > Konten und aktualisiere dann.")
        #expect(AdapterError.auth.message(english, usesCLI: true) == AdapterError.auth.message(english))
        #expect(AdapterError.auth.message(english).contains("gh auth login"))
        #expect(AdapterError.network.message(english, usesCLI: false) == "The hosting platform cannot be reached.")
    }

    @Test("the failure line of a GitLab account asks for a token")
    func gitLabFailureLine() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let failure = AccountsOverview.Failure(account: AccountID("lab"), error: .auth, listFrom: nil)

        #expect(
            failure.line(name: "gitlab.example.com", usesCLI: false, strings: english, now: now, timeZone: zone)
                == "gitlab.example.com: No valid token. Save a token in Settings > Accounts, then refresh. "
                + "– no list yet")
        #expect(
            failure.line(name: "github.com", strings: english, now: now, timeZone: zone).contains("gh auth login"))
    }

    @Test("a GitLab account asks for full project paths; a GitHub account for owner/name")
    func extraRepositoriesLabel() {
        let gitHub = AppSettings.Account.default
        let gitLab = AppSettings.Account(id: AccountID("lab"), platform: "gitlab", host: "gitlab.example.com")

        #expect(english(gitHub.extraRepositoriesKey) == "Extra repositories (owner/name, one per line)")
        #expect(
            english(gitLab.extraRepositoriesKey)
                == "Extra projects (full path such as group/subgroup/project, one per line)")
        #expect(
            german(gitLab.extraRepositoriesKey)
                == "Zusätzliche Projekte (voller Pfad wie gruppe/untergruppe/projekt, einer pro Zeile)")
    }

    @Test("the hint after a platform or host change is true for both")
    func tokenNeededText() {
        #expect(
            english(.accountTokenNeeded)
                == "The platform or host changed: save the settings, then enter the token again.")
        #expect(
            german(.accountTokenNeeded)
                == "Plattform oder Host wurden geändert: Einstellungen sichern, dann Token erneut eingeben.")
    }

    @Test("the group header of a three-part path, with and without the host")
    func groupTitle() throws {
        let cli = try #require(
            MockData.gitLabAccount(now: Date()).first { $0.repository.fullName == "platform/tools/cli" })

        #expect(cli.repository.groupTitle(showsHost: false) == "platform/tools/cli")
        #expect(cli.repository.groupTitle(showsHost: true) == "gitlab.example.com/platform/tools/cli")
    }

    @Test("a refused host is explained for the platform of the account")
    func refusalWording() {
        let refusal = AppController.AccountChange.invalidHost

        #expect(refusal.messageKey(for: .gitHub) == .accountInvalidHost)
        #expect(refusal.messageKey(for: .gitLab) == .accountInvalidHostGitLab)
        #expect(refusal.messageKey(for: nil) == .accountInvalidHost)
        #expect(AppController.AccountChange.duplicate.messageKey(for: .gitLab) == .accountDuplicate)
        #expect(AppController.AccountChange.added(AccountID("x")).messageKey(for: .gitLab) == nil)
    }

    @Test("the host prompt names an example for GitLab")
    func hostPrompt() {
        #expect(Platform.gitHub.hostPrompt(english) == "github.com")
        #expect(Platform.gitLab.hostPrompt(english) == "gitlab.example.com")
    }

    @Test("the sidebar names every pane in both languages, in the order of the sidebar")
    func paneTitles() {
        #expect(
            SettingsPane.allCases.map { $0.title(english) }
                == ["Accounts", "Refresh", "Notifications", "Agent", "General", "Diagnostics"])
        #expect(
            SettingsPane.allCases.map { $0.title(german) }
                == ["Konten", "Abruf", "Mitteilungen", "Agent", "Allgemein", "Diagnose"])
    }

    @Test("every pane has its own symbol")
    func paneSymbols() {
        #expect(
            SettingsPane.allCases.map(\.symbolName)
                == ["person.2", "arrow.clockwise", "bell", "wand.and.sparkles", "gearshape", "stethoscope"])
        // Every symbol exists on this system.
        #expect(
            SettingsPane.allCases.allSatisfy {
                NSImage(systemSymbolName: $0.symbolName, accessibilityDescription: nil) != nil
            })
    }

    @Test("a refusal is shown at the field it is about; a duplicate at the pair of host and login")
    func refusalField() {
        #expect(AppController.AccountChange.invalidHost.field == .host)
        #expect(AppController.AccountChange.invalidLogin.field == .login)
        #expect(AppController.AccountChange.duplicate.field == .hostAndLogin)
        #expect(AppController.AccountChange.added(AccountID("x")).field == nil)
    }

    @Test("a list of names is edited as one name per line; blank lines and spaces around a name are dropped")
    func nameLines() {
        #expect(NameLines.text(of: ["acme/infra", "acme/web"]) == "acme/infra\nacme/web")
        #expect(NameLines.text(of: []) == "")
        #expect(NameLines.names(in: "  acme/infra \n\n\tacme/web\t\r\n   \n") == ["acme/infra", "acme/web"])
        #expect(NameLines.names(in: "") == [])
        #expect(NameLines.names(in: NameLines.text(of: ["vite", "symfony/*"])) == ["vite", "symfony/*"])
    }
}
