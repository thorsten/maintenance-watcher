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
        #expect(checks.first { $0.title == "GitHub CLI" }?.result == .info)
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

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        try await Task.sleep(for: delay)
        return []
    }
}
