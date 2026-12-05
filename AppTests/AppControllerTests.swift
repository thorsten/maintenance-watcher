import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@MainActor
@Suite("Settings applied to the running app")
struct AppControllerTests {
    /// Counts how often an adapter was built, and with which settings.
    @MainActor
    final class Factory {
        private(set) var built: [AppSettings] = []
        private(set) var builtAccounts: [AccountID] = []
        var adapter: any PlatformAdapter = MockAdapter(now: testNow)
        /// Adapters for single accounts; every other account gets `adapter`.
        var adapters: [AccountID: any PlatformAdapter] = [:]
        /// When set, builds every adapter from the account, as the real one takes its host from the account.
        var adapterForAccount: ((AppSettings.Account) -> any PlatformAdapter)?

        func make(_ account: AppSettings.Account, _ settings: AppSettings) -> any PlatformAdapter {
            built.append(settings)
            builtAccounts.append(account.id)
            return adapterForAccount?(account) ?? adapters[account.id] ?? adapter
        }

        /// Fixed ids for new accounts: `added-1`, `added-2`, …
        private var accountsMade = 0
        func makeAccountID() -> AccountID {
            accountsMade += 1
            return AccountID("added-\(accountsMade)")
        }
    }

    let store: SettingsStore
    let tokens = MemoryTokenStore()
    private let loginItem = MemoryLoginItem()
    let logger = RecordingLogger()
    let factory = Factory()

    init() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("maintenance-watcher-controller-\(UUID().uuidString)")
        store = SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
    }

    /// Stands in for Sparkle.
    @MainActor
    final class FakeUpdater: UpdateChecking {
        let isAvailable = true
        let canCheckForUpdates = true
        var checksAutomatically = true
        private(set) var manualChecks = 0
        func checkForUpdates() { manualChecks += 1 }
    }

    func makeController(
        updater: any UpdateChecking = NoUpdater(),
        copied: @escaping @MainActor (String) -> Void = { _ in }
    ) -> AppController {
        let dependencies = AppController.Dependencies(
            settingsStore: store, tokenStore: tokens, loginItem: loginItem, logger: logger,
            makeAdapter: { [factory] account, settings, _ in factory.make(account, settings) },
            copyText: copied,
            updater: updater,
            makeAccountID: { [factory] in factory.makeAccountID() }
        )
        return AppController(dependencies: dependencies) { accounts, _ in
            PullRequestListModel(accounts: accounts, isMock: true, logger: logger, now: { testNow })
        }
    }

    @Test("starts from the stored settings")
    func startsFromFile() {
        var stored = AppSettings()
        stored.general.language = .de
        stored.refresh.intervalMinutes = 10
        stored.scope.ignoredPackages = ["vite"]
        stored.filters = ListFilter(securityOnly: true)
        stored.notifications.ciFailed = false
        store.save(stored)

        let controller = makeController()

        #expect(controller.settings == stored)
        #expect(controller.strings.languageCode == "de")
        #expect(controller.model.refreshInterval == 600)
        #expect(controller.model.ignoreList.packages == ["vite"])
        #expect(controller.model.filter.securityOnly)
        #expect(controller.model.enabledNotificationKinds == [.securityUpdate, .agentPrepared])
        #expect(controller.showsFilter)
        #expect(factory.built.count == 1)
    }

    @Test("a change is saved and applied without building a new adapter")
    func appliesDisplaySettings() async {
        let controller = makeController()
        await controller.model.refresh()
        #expect(controller.model.totalCount == 10)

        let needsRefresh = controller.update { settings in
            settings.general.language = .de
            settings.scope.ignoredRepositories = ["acme/storefront"]
            settings.refresh.intervalMinutes = 1
            settings.refresh.onWake = false
        }

        #expect(!needsRefresh)
        #expect(factory.built.count == 1)
        #expect(controller.strings(.actionRefresh) == "Aktualisieren")
        // The ignore list works on the list that is already there.
        #expect(controller.model.totalCount == 6)
        #expect(controller.model.refreshInterval == 60)
        #expect(!controller.model.refreshesOnWake)
        #expect(store.load().settings == controller.settings)
        #expect(logger.events.contains(.settingsSaved))
    }

    @Test("a change to account, agent or scope builds a new adapter and asks for a refresh")
    func rebuildsAdapter() {
        let controller = makeController()

        #expect(controller.update { $0.accounts[0].host = "github.example.com" })
        #expect(controller.model.accounts.map(\.host) == ["github.example.com"])
        #expect(controller.update { $0.agent.label = "bot" })
        #expect(controller.update { $0.accounts[0].scope.excludedOwners = ["acme"] })
        #expect(controller.model.accounts.first?.source.scope.excludedOwners == ["acme"])
        #expect(controller.update { $0.accounts[0].scope.includeForks = true })
        #expect(!controller.update { $0.scope.ignoredPackages = ["vite"] })
        #expect(!controller.update { $0.scope.ignoredPackages = ["vite"] })

        #expect(factory.built.count == 5)
        #expect(factory.built.last?.agent.label == "bot")
    }

    @Test("the filter persists")
    func filterPersists() {
        let controller = makeController()

        controller.setFilter(ListFilter(updateTypes: [.major], text: "symfony"))

        #expect(controller.model.filter.text == "symfony")
        #expect(store.load().settings.filters == ListFilter(updateTypes: [.major], text: "symfony"))
        #expect(makeController().model.filter.updateTypes == [.major])
    }

    @Test("ignoring from the list hides the items at once and persists")
    func ignoreFromList() async throws {
        let controller = makeController()
        await controller.model.refresh()
        let guzzle = try #require(controller.model.visibleRows.first { $0.number == 412 })
        let infra = try #require(controller.model.visibleRows.first { $0.number == 150 })

        controller.ignorePackage("guzzlehttp/guzzle")
        controller.ignorePackage("guzzlehttp/guzzle")
        controller.ignoreRepository(of: infra)
        controller.ignoreRepository(of: infra)

        #expect(!controller.model.visibleRows.contains { $0.id == guzzle.id || $0.id == infra.id })
        #expect(controller.model.totalCount == 8)
        #expect(controller.model.counter == MockData.needsReviewCount - 2)
        #expect(store.load().settings.scope.ignoredPackages == ["guzzlehttp/guzzle"])
        #expect(store.load().settings.scope.ignoredRepositories == ["acme/infra"])
    }

    @Test("the token goes to the token store and never into settings.json")
    func token() throws {
        let controller = makeController()
        #expect(!controller.hasToken(for: .primary))

        controller.saveToken("placeholder-token-for-test", for: .primary)
        controller.update { $0.refresh.intervalMinutes = 7 }

        #expect(controller.hasToken(for: .primary))
        #expect(tokens.token(for: TokenKey(controller.settings.accounts[0])) == "placeholder-token-for-test")
        #expect(!(try String(contentsOf: store.fileURL, encoding: .utf8)).contains("placeholder-token-for-test"))

        controller.removeToken(for: .primary)
        #expect(!controller.hasToken(for: .primary))
        #expect(tokens.token(for: TokenKey(controller.settings.accounts[0])) == nil)
    }

    @Test("a token belongs to the host it was saved for")
    func tokenPerHost() {
        let controller = makeController()
        controller.saveToken("placeholder-token-for-test", for: .primary)

        controller.update { $0.accounts[0].host = "github.example.com" }

        #expect(!controller.hasToken(for: .primary))
    }

    @Test("the connection test names the account, or says what failed")
    func connectionTest() async {
        let controller = makeController()

        await controller.testConnection(for: .primary)
        #expect(controller.connection[.primary] == .connected("octocat"))

        factory.adapter = MockAdapter.failing(.auth)
        controller.update { $0.accounts[0].host = "github.example.com" }
        #expect(controller.connection[.primary] == nil)
        await controller.testConnection(for: .primary)
        // In the language of the app, which follows the system here.
        #expect(controller.connection[.primary] == .failed(AdapterError.auth.message(controller.strings)))
    }

    @Test("launch at login follows the system; a refusal is shown and the switch goes back")
    func launchAtLogin() {
        let controller = makeController()

        controller.update { $0.general.launchAtLogin = true }
        #expect(loginItem.isEnabled)
        #expect(!controller.loginItemFailed)

        loginItem.refuses = true
        controller.update { $0.general.launchAtLogin = false }

        #expect(controller.loginItemFailed)
        #expect(controller.settings.general.launchAtLogin)
        #expect(store.load().settings.general.launchAtLogin)
    }

    @Test("account entries the app left out of the settings file are logged, by their number only")
    func ignoredEntries() throws {
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let file = """
            {"schema_version": 2, "accounts": [
              {"id": "a", "platform": "github", "host": "github.com"}, {"host": "x"}]}
            """
        try file.write(to: store.fileURL, atomically: true, encoding: .utf8)

        _ = makeController()

        #expect(logger.events.contains(.settingsEntriesIgnored(1)))
    }

    @Test("with an unreadable settings file the app runs on defaults and writes nothing")
    func unreadableFile() throws {
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try "{ broken".write(to: store.fileURL, atomically: true, encoding: .utf8)

        let controller = makeController()
        controller.update { $0.refresh.intervalMinutes = 30 }

        #expect(controller.settingsProblem == .unreadable)
        // The change applies to the running app, but the file is left alone.
        #expect(controller.model.refreshInterval == 1800)
        #expect(try String(contentsOf: store.fileURL, encoding: .utf8) == "{ broken")
        #expect(logger.events.contains(.settingsProblem(.unreadable)))
        #expect(!logger.events.contains(.settingsSaved))
    }

    @Test("updates: the manual check and the switch go to the updater")
    func updates() async {
        let updater = FakeUpdater()
        let controller = makeController(updater: updater)
        controller.update { $0.general.language = .en }
        #expect(controller.updatesAvailable)
        #expect(controller.checksForUpdatesAutomatically)

        controller.checkForUpdates()
        controller.setChecksForUpdatesAutomatically(false)

        #expect(updater.manualChecks == 1)
        #expect(!updater.checksAutomatically)
        #expect(!controller.checksForUpdatesAutomatically)
        await controller.runDiagnostics()
        #expect(controller.report?.text(.english).contains("[info] Updates: automatic check is switched off") == true)
    }

    @Test("a build without a public key has no updater")
    func noUpdater() {
        let controller = makeController()

        #expect(!controller.updatesAvailable)
        #expect(!controller.checksForUpdatesAutomatically)
        controller.checkForUpdates()
    }

    @Test("diagnostics can be copied as text")
    func copyDiagnostics() async {
        var copied: [String] = []
        let controller = makeController(copied: { copied.append($0) })
        controller.update { $0.general.language = .en }

        controller.copyDiagnostics()
        #expect(copied.isEmpty)

        await controller.runDiagnostics()
        controller.copyDiagnostics()

        #expect(controller.report?.accounts.first?.checks.isEmpty == false)
        #expect(copied.count == 1)
        #expect(copied.first?.contains("Pull requests:") == true)
        #expect(logger.events.contains(.diagnosticsRun))
    }
}
