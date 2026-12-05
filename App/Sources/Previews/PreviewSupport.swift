import Foundation
import MaintenanceCore
import SwiftUI

// Every preview is backed by the mock adapter. Nothing here touches the network, the disk, the keychain
// or the login items.

enum PreviewData {
    static let pullRequests = MockData.pullRequests(now: Date())
    /// The states of the agent's status comment that the standard list does not have.
    static let agentStates = MockData.agentStates(now: Date())

    /// A work account on `github.com` and one on `ghe.example.com` that share the name `acme/storefront`.
    static func twoAccounts(
        first: MockAdapter = MockAdapter(),
        second: MockAdapter = MockAdapter(pullRequests: MockData.secondAccount(now: Date()))
    ) -> [PreviewAccount] {
        [
            PreviewAccount(name: "work", host: "github.com", adapter: first),
            PreviewAccount(name: "client", host: "ghe.example.com", adapter: second),
        ]
    }

    /// A GitHub account and a GitLab account on `gitlab.example.com`, whose project `platform/tools/cli` has a
    /// three-part path.
    static func withGitLab() -> [PreviewAccount] {
        [
            PreviewAccount(name: "work", host: "github.com", adapter: MockAdapter()),
            gitLab,
        ]
    }

    /// A GitLab account whose adapter explains itself like the GitLab adapter: details, but no request budget.
    static var gitLab: PreviewAccount {
        PreviewAccount(
            name: "client", host: "gitlab.example.com",
            adapter: DiagnosticsPreviewAdapter(pullRequests: MockData.gitLabAccount(now: Date())),
            platform: "gitlab")
    }

    /// A GitHub account, a GitLab account and an Azure DevOps account in the organisation `contoso`.
    static func withAzureDevOps() -> [PreviewAccount] {
        withGitLab() + [azureDevOps]
    }

    /// An Azure DevOps account whose adapter explains itself with details and reports a request budget.
    static var azureDevOps: PreviewAccount {
        PreviewAccount(
            name: "contoso", host: "dev.azure.com",
            adapter: DiagnosticsPreviewAdapter(
                pullRequests: MockData.azureDevOpsAccount(now: Date()), platform: .azureDevOps,
                budget: RateLimitStatus(limit: 200, remaining: 164, resetAt: Date().addingTimeInterval(300))),
            platform: "azuredevops")
    }

    /// A GitHub account and one of a platform this version does not know.
    static func withUnknownPlatform() -> [PreviewAccount] {
        [
            PreviewAccount(name: "work", host: "github.com", adapter: MockAdapter()),
            PreviewAccount(name: "azure", host: "dev.azure.example.com", adapter: MockAdapter.empty, platform: "azure"),
        ]
    }

    /// An account with long values: a host of 60 characters, twenty owners, and a connection test that fails
    /// with a message of three lines.
    static var longValues: PreviewAccount {
        PreviewAccount(
            name: "maintenance-bot", host: "ghes-updates.build-infrastructure.eu-central-1.example.co.uk",
            adapter: LongValuesPreviewAdapter())
    }
}

/// One account of a preview: its login, its host and the mock adapter behind it.
struct PreviewAccount {
    var name: String
    var host: String
    var adapter: any PlatformAdapter
    var platform = "github"
}

/// A cache that already holds the mock list, twenty minutes old: what the app shows after a restart.
struct PreviewCache: ListCaching {
    var states = [
        AccountID.primary: AccountState(
            pullRequests: PreviewData.pullRequests, fetchedAt: Date().addingTimeInterval(-20 * 60))
    ]

    func load() -> [AccountID: AccountState] { states }

    func save(_ states: [AccountID: AccountState]) {}
}

/// A token store that forgets: nothing is ever kept.
struct NoTokenStore: TokenStoring {
    func token(for key: TokenKey) -> String? { nil }
    func hasToken(for key: TokenKey) -> Bool { false }
    func save(_ token: String, for key: TokenKey) -> Bool { false }
    func delete(account: AccountID) -> Bool { true }
}

/// A token store that holds a placeholder for every account, so a preview can get past the token check.
struct PreviewTokenStore: TokenStoring {
    func token(for key: TokenKey) -> String? { "preview-placeholder" }
    func hasToken(for key: TokenKey) -> Bool { true }
    func save(_ token: String, for key: TokenKey) -> Bool { false }
    func delete(account: AccountID) -> Bool { true }
}

extension AppController {
    /// The id of the account at `index` in a preview with several accounts.
    static func previewID(_ index: Int) -> AccountID {
        index == 0 ? .primary : AccountID("preview-\(index)")
    }

    /// A controller that lives in memory only, with one mock adapter per account.
    static func inMemory(
        accounts: [PreviewAccount],
        settings: AppSettings = AppSettings(),
        cache: any ListCaching = NoListCache(),
        tokenStore: any TokenStoring = NoTokenStore()
    ) -> AppController {
        var settings = settings
        settings.accounts = accounts.enumerated().map { index, account in
            AppSettings.Account(
                id: previewID(index), platform: account.platform, host: account.host, login: account.name)
        }
        let adapters = Dictionary(
            uniqueKeysWithValues: accounts.enumerated().map { (previewID($0.offset), $0.element.adapter) })
        let dependencies = Dependencies(
            settingsStore: nil,
            tokenStore: tokenStore,
            loginItem: MemoryLoginItem(),
            logger: NoLogger(),
            makeAdapter: { account, _, _ in adapters[account.id] ?? MockAdapter.empty }
        )
        let controller = AppController(dependencies: dependencies) { configured, _ in
            PullRequestListModel(accounts: configured, isMock: true, cache: cache)
        }
        controller.apply(settings)
        return controller
    }

    /// A controller that lives in memory only, around one adapter.
    static func inMemory(
        adapter: any PlatformAdapter,
        settings: AppSettings = AppSettings(),
        cache: any ListCaching = NoListCache()
    ) -> AppController {
        let dependencies = Dependencies(
            settingsStore: nil,
            tokenStore: NoTokenStore(),
            loginItem: MemoryLoginItem(),
            logger: NoLogger(),
            makeAdapter: { _, _, _ in adapter }
        )
        let controller = AppController(dependencies: dependencies) { accounts, _ in
            PullRequestListModel(accounts: accounts, isMock: true, cache: cache)
        }
        controller.apply(settings)
        return controller
    }
}

/// Shows the popover for an adapter and refreshes once, as the app does at launch.
struct PreviewHost: View {
    @State private var controller: AppController
    private let expandsAgentRows: Bool

    init(
        adapter: MockAdapter,
        cached: Bool = false,
        language: AppSettings.Language = .en,
        filter: ListFilter = .none,
        expandsAgentRows: Bool = false
    ) {
        self.expandsAgentRows = expandsAgentRows
        var settings = AppSettings()
        settings.general.language = language
        settings.filters = filter
        let cache: any ListCaching = cached ? PreviewCache() : NoListCache()
        let controller = AppController.inMemory(adapter: adapter, settings: settings, cache: cache)
        controller.showsFilter = !filter.isEmpty
        _controller = State(initialValue: controller)
    }

    /// Several accounts. `kept` holds the list, twenty minutes old, that the cache has for the account at
    /// each index.
    init(
        accounts: [PreviewAccount],
        kept: [Int: [UpdatePullRequest]] = [:],
        language: AppSettings.Language = .en
    ) {
        expandsAgentRows = false
        var settings = AppSettings()
        settings.general.language = language
        let fetchedAt = Date().addingTimeInterval(-20 * 60)
        let states = Dictionary(
            uniqueKeysWithValues: kept.map {
                (AppController.previewID($0.key), AccountState(pullRequests: $0.value, fetchedAt: fetchedAt))
            })
        let controller = AppController.inMemory(
            accounts: accounts, settings: settings, cache: PreviewCache(states: states))
        _controller = State(initialValue: controller)
    }

    var body: some View {
        PopoverView(controller: controller)
            .task {
                await controller.model.refresh()
                guard expandsAgentRows else { return }
                for row in controller.model.visibleRows where row.origin == .agent {
                    controller.model.toggleExpanded(row)
                }
            }
    }
}

/// The mock list of a GitLab or Azure DevOps account, with the diagnostics those adapters report: owners from the
/// project paths, counts with the repositories read (one of them without updates), no linked alerts, no token
/// rights. The request budget is `budget`: none for GitLab, which reports none.
struct DiagnosticsPreviewAdapter: PlatformAdapter, RateLimitReporting {
    let platform: Platform
    private let mock: MockAdapter
    private let budget: RateLimitStatus?

    init(pullRequests: [UpdatePullRequest], platform: Platform = .gitLab, budget: RateLimitStatus? = nil) {
        mock = MockAdapter(pullRequests: pullRequests)
        self.platform = platform
        self.budget = budget
    }

    func rateLimitStatus() async -> RateLimitStatus? { budget }

    func checkAuth() async throws -> AccountInfo { try await mock.checkAuth() }

    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope), diagnostics: await refreshDiagnostics())
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        try await mock.listUpdatePullRequests(in: scope)
    }

    func refreshDiagnostics() async -> RefreshDiagnostics? {
        let list = mock.pullRequests
        var details = RefreshDiagnostics()
        details.owners = Array(Set(list.map { $0.repository.fullName.split(separator: "/")[0].description })).sorted()
        details.requestCount = 4
        details.repositoriesRead = Set(list.map(\.repository.fullName)).count + 1
        details.fetchedPullRequests = list.count + 2
        details.updatePullRequests = list.count
        details.skippedPullRequests = 2
        details.partialErrors = ["platform/tools/cli could not be read."]
        return details
    }
}

/// Twenty owners, and a refused connection whose message from the platform runs over three lines.
struct LongValuesPreviewAdapter: PlatformAdapter, OwnerDiscovering {
    let platform: Platform = .gitHub

    func checkAuth() async throws -> AccountInfo {
        throw AdapterError.unexpected(
            "GitHub answered with HTTP status 502 (Bad Gateway).\n"
                + "The enterprise server behind the load balancer did not answer within 30 seconds.\n"
                + "Ask the administrator of ghes-updates.build-infrastructure.eu-central-1.example.co.uk.")
    }

    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope))
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] { [] }

    func discoverOwners() async throws -> [String] {
        (1...20).map { "platform-engineering-team-\($0)" }
    }
}

extension AppController {
    /// A controller with two accounts and an open settings draft.
    static func settingsPreview(
        accounts: [PreviewAccount] = PreviewData.twoAccounts(), language: AppSettings.Language = .en,
        tokenStore: any TokenStoring = NoTokenStore()
    ) -> AppController {
        var settings = AppSettings()
        settings.general.language = language
        let controller = AppController.inMemory(accounts: accounts, settings: settings, tokenStore: tokenStore)
        controller.beginSettings()
        return controller
    }
}

/// The settings window's content at its default size, with a draft open on `pane`. `savingEdit` changes the
/// draft and saves it, as "Save" would; `editing` then changes the open draft without saving; `prepare` runs once
/// the preview shows.
struct SettingsPreview: View {
    @State private var controller: AppController
    private let prepare: @MainActor (AppController) async -> Void

    init(
        accounts: [PreviewAccount] = PreviewData.twoAccounts(), language: AppSettings.Language = .en,
        pane: SettingsPane = .accounts, selected: Int = 0, tokenStore: any TokenStoring = NoTokenStore(),
        savingEdit: ((inout AppSettings) -> Void)? = nil,
        editing: ((inout AppSettings) -> Void)? = nil,
        prepare: @escaping @MainActor (AppController) async -> Void = { _ in }
    ) {
        let controller = AppController.settingsPreview(accounts: accounts, language: language, tokenStore: tokenStore)
        controller.settingsPane = pane
        controller.selectedAccount = AppController.previewID(selected)
        if let savingEdit, var draft = controller.settingsDraft {
            savingEdit(&draft)
            controller.settingsDraft = draft
            _ = controller.saveSettings()
        }
        if let editing {
            controller.editDraft(editing)
        }
        _controller = State(initialValue: controller)
        self.prepare = prepare
    }

    var body: some View {
        SettingsView(controller: controller, onSave: {}, onCancel: {})
            .frame(width: 980, height: 680)
            .task { await prepare(controller) }
    }
}
