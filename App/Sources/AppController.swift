import AppKit
import Foundation
import MaintenanceCore
import Observation

/// Owns the settings and everything that depends on them, and applies a change to the running app.
@MainActor
@Observable
final class AppController {
    enum Screen: Equatable {
        case list
        case settings
    }

    enum ConnectionResult: Equatable {
        case connected(String)
        case failed(String)
    }

    /// What the controller needs from outside. Tests and previews pass stand-ins; nothing here touches the
    /// keychain, the login items or the disk unless the app itself builds it that way.
    struct Dependencies {
        var settingsStore: SettingsStore?
        var tokenStore: any TokenStoring
        var loginItem: any LoginItemControlling
        var logger: any EventLogging
        /// Builds the adapter of one account, with the rules of the current settings.
        var makeAdapter: @MainActor (AppSettings.Account, AppSettings, CredentialResolver) -> any PlatformAdapter
        /// Applies light, dark or the system's appearance.
        var applyTheme: @MainActor (AppSettings.Theme) -> Void = { _ in }
        var setLogLevel: @MainActor (LogLevel) -> Void = { _ in }
        var copyText: @MainActor (String) -> Void = { _ in }
        var updater: any UpdateChecking = NoUpdater()
        /// The id of an account the owner adds.
        var makeAccountID: @MainActor () -> AccountID = { AccountID(UUID().uuidString.lowercased()) }
    }

    private(set) var settings: AppSettings
    private(set) var settingsProblem: SettingsStore.Problem?
    let model: PullRequestListModel

    var screen = Screen.list
    /// Usable height of the display the popover opens on; the popover's height follows it.
    var screenHeight: CGFloat?
    var showsFilter = false

    /// The account Settings shows and works on. Selecting another one empties the typed token and the refusal:
    /// both belong to the account they were made for.
    var selectedAccount: AccountID {
        didSet {
            if selectedAccount != oldValue {
                draftToken = ""
                accountRefusal = nil
            }
        }
    }
    /// The token typed in Settings for the selected account. It goes to the token store only, never into
    /// the settings.
    var draftToken = ""
    /// Why "Done" refused the edits of the selected account.
    var accountRefusal: AccountChange?
    private(set) var owners: [AccountID: [String]] = [:]
    private(set) var isLoadingOwners = false
    private(set) var connection: [AccountID: ConnectionResult] = [:]
    private(set) var isTestingConnection = false
    /// The accounts with a token in the token store, kept here so that the views redraw when it changes.
    private(set) var accountsWithToken: Set<AccountID> = []
    private(set) var tokenSaveFailed = false
    private(set) var loginItemFailed = false
    private(set) var tokenCanWrite: Bool?
    private(set) var report: DiagnosticsReport?
    private(set) var isRunningDiagnostics = false

    let dependencies: Dependencies
    /// Mirrors the updater's own setting, so the switch redraws.
    private(set) var checksForUpdatesAutomatically = false

    var updatesAvailable: Bool { dependencies.updater.isAvailable }

    func setChecksForUpdatesAutomatically(_ enabled: Bool) {
        dependencies.updater.checksAutomatically = enabled
        checksForUpdatesAutomatically = dependencies.updater.checksAutomatically
    }

    /// The manual "Check for Updates…" (F13).
    func checkForUpdates() {
        dependencies.updater.checkForUpdates()
    }

    init(
        dependencies: Dependencies,
        makeModel: @MainActor ([ConfiguredAccount], AppSettings) -> PullRequestListModel
    ) {
        self.dependencies = dependencies
        let loaded = dependencies.settingsStore?.load() ?? SettingsStore.Loaded(settings: AppSettings(), problem: nil)
        settings = loaded.settings
        settingsProblem = loaded.problem
        if let problem = loaded.problem {
            dependencies.logger.log(.settingsProblem(problem))
        }
        selectedAccount = loaded.settings.accounts.first?.id ?? .primary
        let accounts = loaded.settings.usableAccounts.map {
            AppController.configured($0, in: loaded.settings, dependencies: dependencies)
        }
        model = makeModel(accounts, loaded.settings)
        showsFilter = !loaded.settings.filters.isEmpty
        updateTokens()
        configureModel()
        dependencies.applyTheme(settings.general.theme)
        dependencies.setLogLevel(settings.general.logLevel)
        checksForUpdatesAutomatically = dependencies.updater.checksAutomatically
    }

    var strings: Strings { model.strings }

    /// The resolver of one account: its own `gh` path and login, its own token.
    static func resolver(
        for account: AppSettings.Account, dependencies: Dependencies
    ) -> CredentialResolver {
        CredentialResolver(account: account, cli: GitHubCLI(customPath: account.ghPath), store: dependencies.tokenStore)
    }

    /// One account as the model needs it, with its own resolver and adapter.
    private static func configured(
        _ account: AppSettings.Account, in settings: AppSettings, dependencies: Dependencies
    ) -> ConfiguredAccount {
        let adapter = dependencies.makeAdapter(account, settings, resolver(for: account, dependencies: dependencies))
        return ConfiguredAccount(
            id: account.id, host: account.host, displayName: account.displayName, identity: account.identity,
            source: AccountSource(id: account.id, adapter: adapter, scope: account.adapterScope),
            usesCLI: account.usesCLI
        )
    }

    /// The account with this id in the settings.
    func settingsAccount(_ id: AccountID) -> AppSettings.Account? {
        settings.accounts.first { $0.id == id }
    }

    /// The adapter the model uses for this account; nil when the account is not in use.
    private func adapter(for id: AccountID) -> (any PlatformAdapter)? {
        model.accounts.first { $0.id == id }?.source.adapter
    }

    // MARK: Changing settings

    /// Applies new settings: saves them, reconfigures the model, and refreshes when the change affects
    /// what is fetched. Returns true when a refresh is needed; the caller starts it. Hosts are kept in lower
    /// case, so an edit of a host's case alone changes nothing.
    @discardableResult
    func apply(_ new: AppSettings) -> Bool {
        var new = new
        new.accounts = new.accounts.map(\.normalized)
        let old = settings
        guard new != old else { return false }
        settings = new
        if dependencies.settingsStore?.save(new) == true {
            dependencies.logger.log(.settingsSaved)
        }

        let fetchChanged = new.accounts != old.accounts || new.agent != old.agent
        if fetchChanged {
            reconfigureAccounts(from: old)
        }
        configureModel()
        if new.general.theme != old.general.theme {
            dependencies.applyTheme(new.general.theme)
        }
        if new.general.logLevel != old.general.logLevel {
            dependencies.setLogLevel(new.general.logLevel)
        }
        if new.general.launchAtLogin != old.general.launchAtLogin {
            loginItemFailed = !dependencies.loginItem.setEnabled(new.general.launchAtLogin)
            if loginItemFailed {
                // The switch must show what the system really does.
                settings.general.launchAtLogin = dependencies.loginItem.isEnabled
                dependencies.settingsStore?.save(settings)
            }
        }
        forgetConnections(changedFrom: old)
        return fetchChanged
    }

    /// Changes one thing and applies it.
    @discardableResult
    func update(_ change: (inout AppSettings) -> Void) -> Bool {
        var new = settings
        change(&new)
        return apply(new)
    }

    /// Hands the usable accounts to the model. An account that did not change keeps its adapter, unless the
    /// classification rules changed.
    private func reconfigureAccounts(from old: AppSettings) {
        let rebuildsAll = settings.agent != old.agent
        let before = Dictionary(old.accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let current = Dictionary(model.accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let accounts = settings.usableAccounts.map { account in
            if !rebuildsAll, before[account.id] == account, let kept = current[account.id] { return kept }
            return AppController.configured(account, in: settings, dependencies: dependencies)
        }
        model.reconfigure(accounts: accounts)
    }

    /// Forgets the connection test and the owners of every account whose connection changed or that is gone.
    private func forgetConnections(changedFrom old: AppSettings) {
        for account in old.accounts where settingsAccount(account.id)?.connection != account.connection {
            connection[account.id] = nil
            owners[account.id] = nil
        }
        if settingsAccount(selectedAccount) == nil {
            selectedAccount = settings.accounts.first?.id ?? .primary
        }
        updateTokens()
    }

    private func updateTokens() {
        let stored = settings.accounts.filter { dependencies.tokenStore.hasToken(for: TokenKey($0)) }
        accountsWithToken = Set(stored.map(\.id))
    }

    private func configureModel() {
        model.strings = Strings(language: settings.general.language)
        model.ignoreList = settings.ignoreList
        model.filter = settings.filters
        model.refreshInterval = settings.refreshInterval
        model.refreshesOnWake = settings.refresh.onWake
        model.enabledNotificationKinds = settings.enabledNotificationKinds
    }

    // MARK: Filter and ignore list

    func setFilter(_ filter: ListFilter) {
        update { $0.filters = filter }
    }

    func ignoreRepository(of pullRequest: UpdatePullRequest) {
        let name = pullRequest.repository.fullName
        update { settings in
            if !settings.scope.ignoredRepositories.contains(where: { $0.lowercased() == name.lowercased() }) {
                settings.scope.ignoredRepositories.append(name)
            }
        }
    }

    func ignorePackage(_ name: String) {
        update { settings in
            if !settings.scope.ignoredPackages.contains(name) {
                settings.scope.ignoredPackages.append(name)
            }
        }
    }

    // MARK: Account

    func hasToken(for account: AccountID) -> Bool {
        accountsWithToken.contains(account)
    }

    /// Stores the token of one account in the keychain. It is not kept anywhere else.
    func saveToken(_ token: String, for account: AccountID) {
        guard let entry = settingsAccount(account) else { return }
        tokenSaveFailed = !dependencies.tokenStore.save(token, for: TokenKey(entry))
        updateTokens()
        connection[account] = nil
    }

    func removeToken(for account: AccountID) {
        dependencies.tokenStore.delete(account: account)
        updateTokens()
        tokenSaveFailed = false
        connection[account] = nil
    }

    func testConnection(for account: AccountID) async {
        guard !isTestingConnection, let adapter = adapter(for: account) else { return }
        isTestingConnection = true
        defer { isTestingConnection = false }
        do {
            connection[account] = .connected(try await adapter.checkAuth().login)
        } catch let error as AdapterError {
            connection[account] = .failed(error.message(strings, usesCLI: settingsAccount(account)?.usesCLI ?? true))
        } catch {
            connection[account] = .failed(AdapterError.network.message(strings))
        }
    }

    /// The owners a refresh of one account would search, for the switches in Settings (F1).
    func loadOwners(for account: AccountID) async {
        guard !isLoadingOwners, let discovering = adapter(for: account) as? any OwnerDiscovering else { return }
        isLoadingOwners = true
        defer { isLoadingOwners = false }
        if let found = try? await discovering.discoverOwners() {
            owners[account] = found
        }
    }

    func setOwner(_ owner: String, included: Bool, for account: AccountID) {
        update { settings in
            guard let index = settings.accounts.firstIndex(where: { $0.id == account }) else { return }
            settings.accounts[index].scope.excludedOwners.removeAll { $0.lowercased() == owner.lowercased() }
            if !included {
                settings.accounts[index].scope.excludedOwners.append(owner)
            }
        }
    }

    // MARK: Diagnostics

    /// Runs the checks of every account in use at the same time, and those of the app once.
    func runDiagnostics() async {
        guard !isRunningDiagnostics else { return }
        isRunningDiagnostics = true
        defer { isRunningDiagnostics = false }
        dependencies.logger.log(.diagnosticsRun)
        let general = GeneralChecks(
            settingsProblem: settingsProblem, updates: updatesAvailable ? checksForUpdatesAutomatically : nil,
            strings: strings)
        report = await DiagnosticsRunner.report(runners: diagnosticsRunners(), general: general)
        tokenCanWrite = await anyTokenCanWrite()
    }

    func copyDiagnostics() {
        guard let report else { return }
        dependencies.copyText(report.text(strings))
    }
}
