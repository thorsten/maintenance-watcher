import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

/// An adapter that explains itself like the GitHub adapter does.
actor ExplainingAdapter: PlatformAdapter, RateLimitReporting {
    nonisolated let platform: Platform = .gitHub
    private let list: Result<[UpdatePullRequest], AdapterError>
    private let auth: Result<AccountInfo, AdapterError>
    private let details: RefreshDiagnostics
    private let budget: RateLimitStatus?
    private var refreshed = false

    init(
        list: Result<[UpdatePullRequest], AdapterError>,
        auth: Result<AccountInfo, AdapterError> = .success(AccountInfo(login: "octocat")),
        details: RefreshDiagnostics,
        budget: RateLimitStatus? = RateLimitStatus(
            limit: 5000, remaining: 4900, resetAt: testNow.addingTimeInterval(1_500))
    ) {
        self.list = list
        self.auth = auth
        self.details = details
        self.budget = budget
    }

    func checkAuth() async throws -> AccountInfo { try auth.get() }

    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope), diagnostics: await refreshDiagnostics())
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        let result = try list.get()
        refreshed = true
        return result
    }

    func rateLimitStatus() async -> RateLimitStatus? { budget }
    func refreshDiagnostics() async -> RefreshDiagnostics? { refreshed ? details : nil }
}

@Suite("Diagnostics")
struct DiagnosticsTests {
    let directory: URL
    let list = MockData.pullRequests(now: testNow)
    let secret = "placeholder-token-must-not-appear"

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("gh-stub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func cli(loggedIn: Bool?) throws -> GitHubCLI {
        guard let loggedIn else { return GitHubCLI(locations: []) }
        let url = directory.appendingPathComponent(loggedIn ? "gh-in" : "gh-out")
        try "#!/bin/sh\n\(loggedIn ? "echo \(secret)" : "exit 1")\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return GitHubCLI(locations: [url.path])
    }

    var details: RefreshDiagnostics {
        var details = RefreshDiagnostics()
        details.owners = ["octocat", "acme-secret-org"]
        details.requestCount = 14
        details.fetchedPullRequests = 236
        details.updatePullRequests = 10
        details.skippedPullRequests = 1
        details.securityAlertsReadable = true
        details.tokenCanWrite = true
        return details
    }

    func account(
        _ id: String = "primary", host: String = "github.com", login: String = "",
        source: AppSettings.CredentialSource = .automatic
    ) -> AppSettings.Account {
        var account = AppSettings.Account(id: AccountID(id), host: host, login: login)
        account.credentialSource = source
        return account
    }

    func runner(
        _ account: AppSettings.Account, adapter: any PlatformAdapter, cli: GitHubCLI, store: MemoryTokenStore,
        title: String = "Account 1", includeNames: Bool = false, ignoreList: IgnoreList = .empty,
        lastError: AdapterError? = nil, strings: Strings = .english, now: Date = testNow
    ) -> DiagnosticsRunner {
        DiagnosticsRunner(
            resolver: CredentialResolver(account: account, cli: cli, store: store), title: title,
            adapter: adapter, scope: .default, ignoreList: ignoreList, includeNames: includeNames,
            lastError: lastError, strings: strings, now: { now }
        )
    }

    func run(
        adapter: any PlatformAdapter,
        cli: GitHubCLI,
        source: AppSettings.CredentialSource = .automatic,
        ownToken: Bool = false,
        includeNames: Bool = false,
        ignoreList: IgnoreList = .empty,
        problem: SettingsStore.Problem? = nil,
        lastError: AdapterError? = nil,
        strings: Strings = .english
    ) async -> DiagnosticsReport {
        let account = account(source: source)
        let store = MemoryTokenStore()
        if ownToken { store.save(secret, for: TokenKey(account)) }
        let runner = runner(
            account, adapter: adapter, cli: cli, store: store, includeNames: includeNames, ignoreList: ignoreList,
            lastError: lastError, strings: strings)
        return await DiagnosticsRunner.report(
            runners: [runner], general: GeneralChecks(settingsProblem: problem, updates: nil, strings: strings))
    }

    @Test("account entries the app left out of settings.json fail the settings line, with their number")
    func ignoredEntries() {
        let checks = GeneralChecks(settingsProblem: nil, ignoredAccountEntries: 2, updates: nil, strings: .english)

        let check = checks.checks()[0]

        #expect(check.result == .fail)
        #expect(check.detail == Strings.english(.settingsEntriesIgnored, 2))
    }

    func line(_ report: DiagnosticsReport, _ title: String, _ strings: Strings = .english) -> String? {
        report.text(strings).split(separator: "\n").map(String.init).first { $0.contains("] \(title):") }
    }

    @Test("everything in order: every check passes and says what it found")
    func healthy() async throws {
        let adapter = ExplainingAdapter(list: .success(list), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: true))

        #expect(
            report.text(.english) == """
                Account 1
                [pass] GitHub CLI: found and logged in
                [pass] Token: valid, from the GitHub CLI
                [pass] Host: Account 1 is reachable
                [pass] Owners: 2 searched
                [info] Repositories: 4 with open updates
                [pass] Pull requests: 236 open, 10 classified as updates, 1 skipped
                [pass] Rate limit: 4900 of 5000 left, resets in 25 min
                [pass] Security alerts: readable
                [info] Token permissions: the token can also write; a read-only token is sufficient
                [pass] Last error: none

                [pass] Settings file: readable
                [info] Updates: not set up in this build (no public key)
                """)
    }

    @Test("the agent status line says how many agent pull requests carry a status comment")
    func agentStatus() async throws {
        var details = details
        details.agentPullRequests = 2
        details.agentStatusComments = 1
        details.agentCommentsReadable = true
        let adapter = ExplainingAdapter(list: .success(list), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: true))

        #expect(
            line(report, "Agent status") == "[info] Agent status: 1 of 2 agent pull requests carry a status comment")
    }

    @Test("unreadable comments of agent pull requests are reported as a failure")
    func agentCommentsUnreadable() async throws {
        var details = details
        details.agentPullRequests = 2
        details.agentCommentsReadable = false
        let adapter = ExplainingAdapter(list: .success(list), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: true))

        #expect(
            line(report, "Agent status")?.hasPrefix("[FAIL] Agent status: the comments of agent pull requests") == true)
    }

    @Test("names of owners and repositories appear only when the owner opted in")
    func names() async throws {
        let adapter = ExplainingAdapter(list: .success(list), details: details)
        let without = await run(adapter: adapter, cli: try cli(loggedIn: true))
        let with = await run(adapter: adapter, cli: try cli(loggedIn: true), includeNames: true)

        #expect(!without.text(.english).contains("acme"))
        #expect(!without.text(.english).contains("storefront"))
        #expect(line(with, "Owners") == "[pass] Owners: 2 searched: octocat, acme-secret-org")
        #expect(
            line(with, "Repositories")?.hasSuffix("acme/billing-api, acme/docs-site, acme/infra, acme/storefront")
                == true)
    }

    @Test("the report never contains the token or a pull request title")
    func noSecrets() async throws {
        let adapter = ExplainingAdapter(list: .success(list), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: true), ownToken: true, includeNames: true)

        #expect(!report.text(.english).contains(secret))
        #expect(!report.text(.english).contains("Bump"))
        #expect(!report.text(.english).contains("guzzle"))
    }

    @Test("gh missing and no own token: says so and skips what cannot be checked")
    func noCredentials() async throws {
        let adapter = ExplainingAdapter(list: .success(list), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: nil))

        #expect(
            line(report, "GitHub CLI")
                == "[FAIL] GitHub CLI: not found at the Homebrew locations or the configured path")
        #expect(line(report, "Token") == "[FAIL] Token: no token available")
        #expect(line(report, "Host") == "[info] Host: Account 1 was not checked, because no token is available")
        #expect(line(report, "Pull requests") == "[info] Pull requests: not checked, because the refresh failed")
    }

    @Test("gh logged out, own token in the keychain: the own token is used")
    func ownTokenFallback() async throws {
        let adapter = ExplainingAdapter(list: .success(list), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: false), ownToken: true)

        #expect(line(report, "GitHub CLI") == "[FAIL] GitHub CLI: found, but not logged in for this host")
        #expect(line(report, "Token") == "[pass] Token: valid, own token from the keychain")
    }

    @Test("own token only: the CLI is not part of the picture")
    func ownTokenOnly() async throws {
        let adapter = ExplainingAdapter(list: .success(list), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: true), source: .token, ownToken: true)

        #expect(line(report, "GitHub CLI") == "[info] GitHub CLI: not used: the credential source is the own token")
        #expect(line(report, "Token")?.contains("own token from the keychain") == true)
    }

    @Test("a rejected token: the host is reachable, the token is not valid")
    func rejectedToken() async throws {
        let adapter = ExplainingAdapter(list: .failure(.auth), auth: .failure(.auth), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: true))

        #expect(line(report, "Token") == "[FAIL] Token: the hosting platform rejected the token")
        #expect(line(report, "Host") == "[pass] Host: Account 1 is reachable")
        #expect(line(report, "Last error")?.hasPrefix("[FAIL] Last error: Not signed in.") == true)
    }

    @Test("offline: the host cannot be reached")
    func offline() async throws {
        let adapter = ExplainingAdapter(list: .failure(.network), auth: .failure(.network), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: true))

        #expect(line(report, "Host") == "[FAIL] Host: Account 1 cannot be reached")
        #expect(line(report, "Last error") == "[FAIL] Last error: The hosting platform cannot be reached.")
    }

    @Test("why nothing shows up: everything is hidden, alerts unreadable, budget low, settings broken")
    func problems() async throws {
        var details = details
        details.securityAlertsReadable = false
        details.tokenCanWrite = nil
        details.partialErrors = ["Resource protected by organization SAML enforcement: acme-secret-org"]
        let low = RateLimitStatus(limit: 5000, remaining: 12, resetAt: testNow.addingTimeInterval(120))
        let adapter = ExplainingAdapter(list: .success(list), details: details, budget: low)

        let report = await run(
            adapter: adapter, cli: try cli(loggedIn: true),
            ignoreList: IgnoreList(repositories: ["acme/storefront", "acme/infra"]), problem: .newerVersion(4)
        )

        #expect(line(report, "Pull requests")?.hasSuffix("5 of the updates are hidden by the ignore list") == true)
        #expect(line(report, "Rate limit") == "[FAIL] Rate limit: 12 of 5000 left, resets in 2 min")
        #expect(line(report, "Security alerts")?.hasPrefix("[FAIL] Security alerts: not readable") == true)
        #expect(line(report, "Token permissions")?.contains("not reported") == true)
        #expect(line(report, "Partial errors")?.hasPrefix("[FAIL] Partial errors: 1 ") == true)
        #expect(!report.text(.english).contains("acme-secret-org"))
        #expect(line(report, "Settings file")?.contains("newer version (schema 4)") == true)
    }

    @Test("an unexpected error is named only by its kind unless names are allowed")
    func unexpectedError() async throws {
        let error = AdapterError.unexpected("Could not resolve acme/secret-project")
        let adapter = ExplainingAdapter(list: .failure(error), details: details)

        let hidden = await run(adapter: adapter, cli: try cli(loggedIn: true))
        let shown = await run(adapter: adapter, cli: try cli(loggedIn: true), includeNames: true)

        #expect(line(hidden, "Last error") == "[FAIL] Last error: unexpected")
        let sentence = "Unexpected answer from the hosting platform: Could not resolve acme/secret-project"
        #expect(line(shown, "Last error") == "[FAIL] Last error: \(sentence)")
    }

    @Test("an adapter that cannot explain itself still gets a report")
    func plainAdapter() async throws {
        let report = await run(adapter: MockAdapter(now: testNow), cli: try cli(loggedIn: true))

        #expect(line(report, "Owners") == "[info] Owners: not reported by this adapter")
        #expect(line(report, "Pull requests") == "[pass] Pull requests: 10 open, 10 classified as updates, 0 skipped")
        #expect(line(report, "Rate limit") == "[info] Rate limit: not reported by this adapter")
    }

    @Test("the report follows the language")
    func german() async throws {
        let adapter = ExplainingAdapter(list: .success(list), details: details)
        let german = Strings(language: .de)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: true), strings: german)

        #expect(line(report, "Token", german) == "[ok] Token: gültig, aus der GitHub CLI")
        #expect(report.text(german).contains("[ok] Rate Limit: 4900 von 5000 übrig"))
    }
}
