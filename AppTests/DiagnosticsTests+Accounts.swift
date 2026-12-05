import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// The checks of several accounts, and the report that joins them.
extension DiagnosticsTests {
    /// A work account on a company host and a private one, the work one failing with `error`.
    private func twoAccounts(includeNames: Bool, error: AdapterError = .auth) async throws -> DiagnosticsReport {
        let work = account("work", host: "ghe.example.com", login: "work", source: .token)
        let home = account("home", login: "octocat", source: .token)
        let store = MemoryTokenStore()
        store.save(secret, for: TokenKey(work))
        store.save(secret, for: TokenKey(home))
        let failing = ExplainingAdapter(list: .failure(error), auth: .failure(error), details: details)
        let healthy = ExplainingAdapter(list: .success(list), details: details)
        let cli = try cli(loggedIn: true)
        let runners = [
            runner(
                work, adapter: failing, cli: cli, store: store,
                title: includeNames ? "ghe.example.com (work)" : "Account 1",
                includeNames: includeNames),
            runner(
                home, adapter: healthy, cli: cli, store: store,
                title: includeNames ? "github.com (octocat)" : "Account 2",
                includeNames: includeNames),
        ]
        return await DiagnosticsRunner.report(
            runners: runners, general: GeneralChecks(settingsProblem: nil, updates: true, strings: .english))
    }

    @Test("with names the details name the host and the account")
    func namedDetails() async throws {
        let adapter = ExplainingAdapter(list: .success(list), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: true), includeNames: true)

        #expect(line(report, "Token") == "[pass] Token: valid, from the GitHub CLI, account octocat")
        #expect(line(report, "Host") == "[pass] Host: github.com is reachable")
    }

    @Test("a GitLab account never runs the GitHub CLI, whatever its credential source says")
    func gitLabNeverRunsCLI() async throws {
        let marker = directory.appendingPathComponent("gh-was-run").path
        let url = directory.appendingPathComponent("gh-marker")
        try "#!/bin/sh\ntouch '\(marker)'\necho \(secret)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        var settingsAccount = AppSettings.Account(id: AccountID("lab"), platform: "gitlab", host: "gitlab.example.com")
        settingsAccount.credentialSource = .automatic
        let store = MemoryTokenStore()
        store.save(secret, for: TokenKey(settingsAccount))
        let runner = runner(
            settingsAccount, adapter: ExplainingAdapter(list: .success(list), details: details),
            cli: GitHubCLI(locations: [url.path]), store: store)

        let checks = await runner.run()

        #expect(!FileManager.default.fileExists(atPath: marker))
        #expect(!checks.contains { ($0.title + $0.detail).contains("GitHub CLI") || $0.detail.contains("gh ") })
    }

    /// A GitLab account with a token in the keychain, checked through `GitLabStubAdapter`.
    func gitLabReport(
        names: Bool, language: AppSettings.Language = .en, partial: [String] = [], token: Bool = true,
        owners: [String] = ["platform-secret-group"], repositoriesRead: Int? = nil, lastError: AdapterError? = nil
    ) async throws -> DiagnosticsReport {
        var settingsAccount = AppSettings.Account(id: AccountID("lab"), platform: "gitlab", host: "gitlab.example.com")
        settingsAccount.credentialSource = .token
        let store = MemoryTokenStore()
        if token { store.save(secret, for: TokenKey(settingsAccount)) }
        var details = RefreshDiagnostics()
        details.owners = owners
        details.requestCount = 3
        details.repositoriesRead = repositoriesRead
        details.fetchedPullRequests = 12
        details.skippedPullRequests = 1
        details.partialErrors = partial
        let strings = Strings(language: language)
        let runner = runner(
            settingsAccount, adapter: GitLabStubAdapter(list: list, details: details), cli: try cli(loggedIn: nil),
            store: store, title: names ? "gitlab.example.com" : "Account 1", includeNames: names,
            lastError: lastError, strings: strings)
        return await DiagnosticsRunner.report(
            runners: [runner], general: GeneralChecks(settingsProblem: nil, updates: nil, strings: strings))
    }

    @Test("a GitLab account explains what GitLab does not report, in English and German")
    func gitLabTexts() async throws {
        let english = try await gitLabReport(names: false)
        let german = try await gitLabReport(names: false, language: .de)

        #expect(
            line(english, "Security alerts")
                == "[info] Security alerts: Security updates are recognised by [SECURITY] in the title and the label "
                + "security; GitLab reports no linked alerts.")
        #expect(line(english, "Rate limit") == "[info] Rate limit: GitLab reports no request budget.")
        #expect(
            line(english, "Token permissions")
                == "[info] Token permissions: GitLab does not report what the token may do. "
                + "Use a token with the scope read_api only.")
        #expect(
            german.text(Strings(language: .de)).contains(
                "Security-Updates werden an [SECURITY] im Titel und am Label security erkannt; "
                    + "GitLab meldet keine verknüpften Alerts."))
        #expect(german.text(Strings(language: .de)).contains("GitLab meldet kein Anfrage-Budget."))
        #expect(
            german.text(Strings(language: .de)).contains(
                "GitLab meldet nicht, was der Token darf. Verwende einen Token nur mit dem Scope read_api."))
    }

    @Test("the partial errors of a GitLab account are explained in neutral words, in German too")
    func gitLabPartialText() async throws {
        let german = try await gitLabReport(names: false, language: .de, partial: ["a/b could not be read."])

        #expect(
            line(german, "Teilfehler", Strings(language: .de))
                == "[FEHLER] Teilfehler: 1: Die Plattform hat zusammen mit den Daten Fehler gemeldet.")
    }

    @Test("a GitHub account keeps the single sign-on hint with its partial errors")
    func gitHubPartialText() async throws {
        var details = details
        details.partialErrors = ["acme"]
        let adapter = ExplainingAdapter(list: .success(list), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: true))

        #expect(
            line(report, "Partial errors")
                == "[FAIL] Partial errors: 1 (for example an organisation that requires single sign-on)")
    }

    @Test("a GitLab account reports its token from the keychain without showing it")
    func gitLabToken() async throws {
        let with = try await gitLabReport(names: false)
        let without = try await gitLabReport(names: false, token: false)

        #expect(line(with, "Token") == "[pass] Token: valid, own token from the keychain")
        #expect(line(without, "Token") == "[FAIL] Token: no token available")
        #expect(!with.text(.english).contains(secret))
    }

    @Test("a GitLab account counts requests, updates and partial errors like a GitHub one")
    func gitLabCounts() async throws {
        let report = try await gitLabReport(names: true, partial: ["platform/tools/cli could not be read."])

        #expect(line(report, "Owners") == "[pass] Owners: 1 searched: platform-secret-group")
        #expect(line(report, "Pull requests") == "[pass] Pull requests: 12 open, 10 classified as updates, 1 skipped")
        #expect(line(report, "Partial errors")?.contains("platform/tools/cli could not be read.") == true)
    }

    @Test("without names a GitLab report hides owners, project paths and partial error lines")
    func gitLabWithoutNames() async throws {
        let report = try await gitLabReport(names: false, partial: ["platform/tools/cli could not be read."])
        let text = report.text(.english)

        #expect(line(report, "Owners") == "[pass] Owners: 1 searched")
        #expect(
            line(report, "Partial errors") == "[FAIL] Partial errors: 1: The platform sent errors together with data.")
        #expect(!text.contains("single sign-on"))
        #expect(!text.contains("platform-secret"))
        #expect(!text.contains("platform/tools"))
        #expect(!text.contains("gitlab.example.com"))
    }

    @Test("each account gets its own block, in the order of the accounts")
    func blocks() async throws {
        let report = try await twoAccounts(includeNames: false)

        #expect(report.accounts.map(\.id) == [AccountID("work"), AccountID("home")])
        #expect(report.accounts[0].checks.contains { $0.title == "Token" && $0.result == .fail })
        #expect(report.accounts[0].checks.contains { $0.title == "Last error" && $0.result == .fail })
        #expect(report.accounts[1].checks.allSatisfy { $0.result != .fail })
    }

    func slowRunners(_ delays: [Duration]) throws -> [DiagnosticsRunner] {
        let store = MemoryTokenStore()
        let cli = try cli(loggedIn: true)
        return delays.enumerated().map { index, delay in
            let account = account("slow-\(index)", host: "h\(index).example.com", source: .token)
            store.save(secret, for: TokenKey(account))
            return runner(
                account, adapter: SlowAdapter(delay: delay), cli: cli, store: store, title: "Account \(index + 1)")
        }
    }

    @Test("the result keeps the order of the accounts, whichever finishes first")
    func order() async throws {
        let runners = try slowRunners([.milliseconds(150), .milliseconds(1)])
        let general = GeneralChecks(settingsProblem: nil, updates: nil, strings: .english)

        let report = await DiagnosticsRunner.report(runners: runners, general: general)

        #expect(report.accounts.map(\.title) == ["Account 1", "Account 2"])
    }

    @Test("the accounts are checked at the same time")
    func concurrent() async throws {
        // Each account waits twice (sign-in check, list): one after the other would take a second.
        let runners = try slowRunners([.milliseconds(250), .milliseconds(250)])
        let general = GeneralChecks(settingsProblem: nil, updates: nil, strings: .english)

        let clock = ContinuousClock()
        let start = clock.now
        _ = await DiagnosticsRunner.report(runners: runners, general: general)

        #expect(clock.now - start < .milliseconds(850))
    }

    @Test("without names the blocks are called Account 1 and Account 2")
    func numbered() async throws {
        let report = try await twoAccounts(includeNames: false)
        let text = report.text(.english)

        #expect(report.accounts.map(\.title) == ["Account 1", "Account 2"])
        #expect(text.contains("Account 1\n"))
        #expect(!text.contains("ghe.example.com"))
        #expect(!text.contains("github.com"))
        #expect(!text.contains("work"))
        #expect(!text.contains("octocat"))
    }

    @Test("with names a block is headed by host and login")
    func named() async throws {
        let report = try await twoAccounts(includeNames: true)

        #expect(report.accounts.map(\.title) == ["ghe.example.com (work)", "github.com (octocat)"])
        #expect(report.text(.english).contains("ghe.example.com (work)\n"))
    }

    @Test("the global checks appear once")
    func general() async throws {
        let report = try await twoAccounts(includeNames: false)
        let titles = report.accounts.flatMap(\.checks).map(\.title)

        #expect(report.general.map(\.title) == ["Settings file", "Updates"])
        #expect(!titles.contains("Settings file"))
        #expect(!titles.contains("Updates"))
        #expect(report.text(.english).components(separatedBy: "Settings file:").count == 2)
    }

    @Test("the text never contains a token")
    func noTokenInBlocks() async throws {
        for names in [false, true] {
            let report = try await twoAccounts(includeNames: names)
            #expect(!report.text(.english).contains(secret))
            #expect(!report.text(Strings(language: .de)).contains(secret))
        }
    }
}

/// An adapter that answers after a delay.
actor SlowAdapter: PlatformAdapter {
    nonisolated let platform: Platform = .gitHub
    private let delay: Duration

    init(delay: Duration) { self.delay = delay }

    func checkAuth() async throws -> AccountInfo {
        try await Task.sleep(for: delay)
        return AccountInfo(login: "octocat")
    }

    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope))
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        try await Task.sleep(for: delay)
        return []
    }
}

/// An adapter that explains itself like the GitLab adapter does: it reports details but no request budget.
actor GitLabStubAdapter: PlatformAdapter {
    nonisolated let platform: Platform = .gitLab
    private let list: [UpdatePullRequest]
    private let details: RefreshDiagnostics
    private var refreshed = false

    init(list: [UpdatePullRequest], details: RefreshDiagnostics) {
        self.list = list
        self.details = details
    }

    func checkAuth() async throws -> AccountInfo { AccountInfo(login: "tester") }

    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope), diagnostics: await refreshDiagnostics())
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        refreshed = true
        return list
    }

    func refreshDiagnostics() async -> RefreshDiagnostics? { refreshed ? details : nil }
}
