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
        /// Builds the adapter for the current settings.
        var makeAdapter: @MainActor (AppSettings, CredentialResolver) -> any PlatformAdapter
        /// Applies light, dark or the system's appearance.
        var applyTheme: @MainActor (AppSettings.Theme) -> Void = { _ in }
        var setLogLevel: @MainActor (LogLevel) -> Void = { _ in }
        var copyText: @MainActor (String) -> Void = { _ in }
        var updater: any UpdateChecking = NoUpdater()
    }

    private(set) var settings: AppSettings
    private(set) var settingsProblem: SettingsStore.Problem?
    let model: PullRequestListModel

    var screen = Screen.list
    /// Usable height of the display the popover opens on; the popover's height follows it.
    var screenHeight: CGFloat?
    var showsFilter = false

    private(set) var owners: [String] = []
    private(set) var isLoadingOwners = false
    private(set) var connection: ConnectionResult?
    private(set) var isTestingConnection = false
    private(set) var hasToken = false
    private(set) var tokenSaveFailed = false
    private(set) var loginItemFailed = false
    private(set) var tokenCanWrite: Bool?
    private(set) var report: DiagnosticsReport?
    private(set) var isRunningDiagnostics = false

    private let dependencies: Dependencies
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
        makeModel: @MainActor (any PlatformAdapter, AppSettings) -> PullRequestListModel
    ) {
        self.dependencies = dependencies
        let loaded = dependencies.settingsStore?.load() ?? SettingsStore.Loaded(settings: AppSettings(), problem: nil)
        settings = loaded.settings
        settingsProblem = loaded.problem
        if let problem = loaded.problem {
            dependencies.logger.log(.settingsProblem(problem))
        }
        let resolver = AppController.resolver(for: loaded.settings, dependencies: dependencies)
        model = makeModel(dependencies.makeAdapter(loaded.settings, resolver), loaded.settings)
        showsFilter = !loaded.settings.filters.isEmpty
        hasToken = dependencies.tokenStore.hasToken(host: loaded.settings.account.host)
        configureModel(adapterChanged: false)
        dependencies.applyTheme(settings.general.theme)
        dependencies.setLogLevel(settings.general.logLevel)
        checksForUpdatesAutomatically = dependencies.updater.checksAutomatically
    }

    var strings: Strings { model.strings }

    private static func resolver(for settings: AppSettings, dependencies: Dependencies) -> CredentialResolver {
        CredentialResolver(
            source: settings.account.credentialSource,
            cli: GitHubCLI(customPath: settings.account.ghPath),
            store: dependencies.tokenStore
        )
    }

    private var resolver: CredentialResolver {
        AppController.resolver(for: settings, dependencies: dependencies)
    }

    // MARK: Changing settings

    /// Applies new settings: saves them, reconfigures the model, and refreshes when the change affects
    /// what is fetched. Returns true when a refresh is needed; the caller starts it.
    @discardableResult
    func apply(_ new: AppSettings) -> Bool {
        let old = settings
        guard new != old else { return false }
        settings = new
        if dependencies.settingsStore?.save(new) == true {
            dependencies.logger.log(.settingsSaved)
        }

        let fetchChanged =
            new.account != old.account || new.agent != old.agent || new.scope.fetchRelevant != old.scope.fetchRelevant
        configureModel(adapterChanged: fetchChanged)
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
        if new.account != old.account {
            connection = nil
            owners = []
            hasToken = dependencies.tokenStore.hasToken(host: new.account.host)
        }
        return fetchChanged
    }

    /// Changes one thing and applies it.
    @discardableResult
    func update(_ change: (inout AppSettings) -> Void) -> Bool {
        var new = settings
        change(&new)
        return apply(new)
    }

    private func configureModel(adapterChanged: Bool) {
        if adapterChanged {
            model.reconfigure(
                adapter: dependencies.makeAdapter(settings, resolver), host: settings.account.host,
                scope: settings.adapterScope
            )
        }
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

    /// Stores the token in the keychain. It is not kept anywhere else.
    func saveToken(_ token: String) {
        let saved = dependencies.tokenStore.save(token, host: settings.account.host)
        tokenSaveFailed = !saved
        hasToken = dependencies.tokenStore.hasToken(host: settings.account.host)
        connection = nil
    }

    func removeToken() {
        dependencies.tokenStore.delete(host: settings.account.host)
        hasToken = dependencies.tokenStore.hasToken(host: settings.account.host)
        tokenSaveFailed = false
        connection = nil
    }

    func testConnection() async {
        guard !isTestingConnection else { return }
        isTestingConnection = true
        defer { isTestingConnection = false }
        do {
            let account = try await model.adapter.checkAuth()
            connection = .connected(account.login)
        } catch let error as AdapterError {
            connection = .failed(error.message(strings))
        } catch {
            connection = .failed(AdapterError.network.message(strings))
        }
    }

    /// The owners a refresh would search, for the switches in Settings (F1).
    func loadOwners() async {
        guard !isLoadingOwners, let discovering = model.adapter as? any OwnerDiscovering else { return }
        isLoadingOwners = true
        defer { isLoadingOwners = false }
        if let found = try? await discovering.discoverOwners() {
            owners = found
        }
    }

    func setOwner(_ owner: String, included: Bool) {
        update { settings in
            settings.scope.excludedOwners.removeAll { $0.lowercased() == owner.lowercased() }
            if !included {
                settings.scope.excludedOwners.append(owner)
            }
        }
    }

    // MARK: Diagnostics

    func runDiagnostics() async {
        guard !isRunningDiagnostics else { return }
        isRunningDiagnostics = true
        defer { isRunningDiagnostics = false }
        dependencies.logger.log(.diagnosticsRun)
        let runner = DiagnosticsRunner(
            host: settings.account.host,
            credentialSource: settings.account.credentialSource,
            cli: GitHubCLI(customPath: settings.account.ghPath),
            resolver: resolver,
            adapter: model.adapter,
            scope: settings.adapterScope,
            ignoreList: settings.ignoreList,
            includeNames: settings.general.diagnosticsIncludeNames,
            settingsProblem: settingsProblem,
            lastError: model.error,
            updates: updatesAvailable ? checksForUpdatesAutomatically : nil,
            strings: strings
        )
        report = await runner.run()
        tokenCanWrite = await (model.adapter as? any DiagnosticsReporting)?.refreshDiagnostics()?.tokenCanWrite
    }

    func copyDiagnostics() {
        guard let report else { return }
        dependencies.copyText(report.text(strings))
    }
}

extension AppSettings.ScopeSettings {
    /// The part of the scope that changes what is fetched. The ignore lists only change what is shown.
    fileprivate var fetchRelevant: [String] {
        excludedOwners + ["|"] + extraRepositories + ["|", "\(includeForks)", "\(includeArchived)"]
    }
}
