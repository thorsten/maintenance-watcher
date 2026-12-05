import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// What Diagnostics says about an Azure DevOps account.
extension DiagnosticsTests {
    /// An Azure DevOps account with a token in the keychain, checked through `AzureDevOpsStubAdapter`.
    func azureReport(
        names: Bool, language: AppSettings.Language = .en, token: Bool = true,
        budget: RateLimitStatus? = nil, repositoriesRead: Int? = 4
    ) async throws -> DiagnosticsReport {
        var settingsAccount = AppSettings.Account(
            id: AccountID("azure"), platform: "azuredevops", host: "dev.azure.com", login: "contoso-secret-org")
        settingsAccount.credentialSource = .token
        let store = MemoryTokenStore()
        if token { store.save(secret, for: TokenKey(settingsAccount)) }
        var details = RefreshDiagnostics()
        details.owners = ["Platform-Secret-Project"]
        details.requestCount = 3
        details.repositoriesRead = repositoriesRead
        details.fetchedPullRequests = 12
        details.skippedPullRequests = 1
        let strings = Strings(language: language)
        let runner = runner(
            settingsAccount, adapter: AzureDevOpsStubAdapter(list: list, details: details, budget: budget),
            cli: try cli(loggedIn: nil), store: store, title: names ? "contoso-secret-org" : "Account 1",
            includeNames: names, strings: strings)
        return await DiagnosticsRunner.report(
            runners: [runner], general: GeneralChecks(settingsProblem: nil, updates: nil, strings: strings))
    }

    @Test("an Azure DevOps account has no GitHub CLI row and reports its token from the keychain")
    func azureToken() async throws {
        let with = try await azureReport(names: false)
        let without = try await azureReport(names: false, token: false)

        #expect(line(with, "GitHub CLI") == nil)
        #expect(line(with, "Token") == "[pass] Token: valid, own token from the keychain")
        #expect(line(without, "Token") == "[FAIL] Token: no token available")
        #expect(!with.text(.english).contains(secret))
    }

    @Test("with names the token line names the person, not the identity's id")
    func azureTokenNamesThePerson() async throws {
        let named = try await azureReport(names: true)

        #expect(line(named, "Token")?.contains("Tessa Tester") == true)
        #expect(!named.text(.english).contains("11111111-2222-3333-4444-555555555555"))
    }

    @Test("an Azure DevOps account explains what Azure DevOps does not report, in English and German")
    func azureTexts() async throws {
        let english = try await azureReport(names: false)
        let german = try await azureReport(names: false, language: .de)
        let germanText = german.text(Strings(language: .de))

        #expect(
            line(english, "Security alerts")
                == "[info] Security alerts: Security updates are recognised by [SECURITY] in the title and the "
                + "label security; Azure DevOps reports no linked alerts.")
        #expect(
            line(english, "Token permissions")
                == "[info] Token permissions: Azure DevOps does not report what the token may do. "
                + "Use a token with the scope Code (Read) only.")
        #expect(
            germanText.contains(
                "Security-Updates werden an [SECURITY] im Titel und am Label security erkannt; "
                    + "Azure DevOps meldet keine verknüpften Alerts."))
        #expect(
            germanText.contains(
                "Azure DevOps meldet nicht, was der Token darf. Verwende einen Token nur mit dem Bereich Code (Lesen)."
            ))
    }

    @Test("the budget line shows what the adapter reports, or that nothing was reported yet")
    func azureBudget() async throws {
        let reported = try await azureReport(
            names: false, budget: RateLimitStatus(limit: 200, remaining: 150, resetAt: testNow.addingTimeInterval(300)))
        let past = try await azureReport(
            names: false, budget: RateLimitStatus(limit: 200, remaining: 150, resetAt: testNow.addingTimeInterval(-60)))
        let reportedGerman = try await azureReport(
            names: false, language: .de,
            budget: RateLimitStatus(limit: 200, remaining: 150, resetAt: testNow.addingTimeInterval(300)))
        let partial = try await azureReport(
            names: false, budget: RateLimitStatus(limit: 200, remaining: 150, resetAt: testNow.addingTimeInterval(301)))
        let notYet = try await azureReport(names: false)
        let endless = try await azureReport(
            names: false,
            budget: RateLimitStatus(limit: 200, remaining: 150, resetAt: Date(timeIntervalSince1970: .infinity)))
        let farAway = try await azureReport(
            names: false,
            budget: RateLimitStatus(limit: 200, remaining: 150, resetAt: Date(timeIntervalSince1970: 1e30)))
        let german = try await azureReport(names: false, language: .de)

        #expect(line(reported, "Rate limit") == "[pass] Rate limit: 150 of 200 left, resets in 5 min")
        #expect(line(past, "Rate limit") == "[pass] Rate limit: 150 of 200 left, resets in 0 min")
        #expect(line(partial, "Rate limit") == "[pass] Rate limit: 150 of 200 left, resets in 6 min")
        #expect(
            reportedGerman.text(Strings(language: .de)).contains("150 von 200 übrig, Zurücksetzung in 5 Min."))
        // A time no platform means does not stop the app: no minutes, or a year of them at most.
        #expect(line(endless, "Rate limit") == "[pass] Rate limit: 150 of 200 left, resets in 0 min")
        #expect(line(farAway, "Rate limit") == "[pass] Rate limit: 150 of 200 left, resets in 525600 min")
        #expect(line(notYet, "Rate limit") == "[info] Rate limit: No request budget reported yet.")
        #expect(german.text(Strings(language: .de)).contains("Noch kein Anfragebudget gemeldet."))
    }

    @Test("an Azure DevOps account shows its requests and the repositories read, the same with and without names")
    func azureRequests() async throws {
        let named = try await azureReport(names: true)
        let anonymous = try await azureReport(names: false)
        let german = try await azureReport(names: false, language: .de)

        #expect(line(named, "Requests") == "[info] Requests: 3 for 4 repositories")
        #expect(line(anonymous, "Requests") == "[info] Requests: 3 for 4 repositories")
        #expect(line(german, "Anfragen", Strings(language: .de)) == "[Info] Anfragen: 3 für 4 Repositories")
    }

    @Test("without names an Azure DevOps report hides the organisation, project and repository names")
    func azureWithoutNames() async throws {
        let anonymous = try await azureReport(names: false).text(.english)
        let named = try await azureReport(names: true)

        #expect(!anonymous.contains("contoso-secret-org"))
        #expect(!anonymous.contains("Platform-Secret-Project"))
        #expect(!anonymous.contains("acme/"))
        #expect(!anonymous.contains(secret))
        #expect(line(named, "Owners") == "[pass] Owners: 1 searched: Platform-Secret-Project")
        #expect(!named.text(.english).contains(secret))
    }

    @Test("a GitLab account keeps its own request and budget wording")
    func gitLabWordingStays() async throws {
        let report = try await gitLabReport(names: false, repositoriesRead: 4)

        #expect(line(report, "Requests") == "[info] Requests: 3 for 4 projects")
        #expect(line(report, "Rate limit") == "[info] Rate limit: GitLab reports no request budget.")
    }
}

/// An adapter that explains itself like the Azure DevOps adapter does: details, and a request budget only once
/// the service has sent one.
actor AzureDevOpsStubAdapter: PlatformAdapter, RateLimitReporting {
    nonisolated let platform: Platform = .azureDevOps
    private let list: [UpdatePullRequest]
    private let details: RefreshDiagnostics
    private let budget: RateLimitStatus?
    private var refreshed = false

    init(list: [UpdatePullRequest], details: RefreshDiagnostics, budget: RateLimitStatus?) {
        self.list = list
        self.details = details
        self.budget = budget
    }

    func checkAuth() async throws -> AccountInfo {
        AccountInfo(login: "11111111-2222-3333-4444-555555555555", displayName: "Tessa Tester")
    }

    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope), diagnostics: await refreshDiagnostics())
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        refreshed = true
        return list
    }

    func rateLimitStatus() async -> RateLimitStatus? { budget }
    func refreshDiagnostics() async -> RefreshDiagnostics? { refreshed ? details : nil }
}
