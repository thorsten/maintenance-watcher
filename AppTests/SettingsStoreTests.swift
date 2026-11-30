import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("settings.json")
struct SettingsStoreTests {
    private let store: SettingsStore

    init() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("maintenance-watcher-settings-\(UUID().uuidString)")
        store = SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
    }

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try text.write(to: store.fileURL, atomically: true, encoding: .utf8)
    }

    private func fileText() throws -> String {
        try String(contentsOf: store.fileURL, encoding: .utf8)
    }

    private func fileObject() throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: store.fileURL)) as? [String: Any])
    }

    @Test("without a file the defaults apply and nothing is wrong")
    func defaults() {
        let loaded = store.load()

        #expect(loaded.problem == nil)
        #expect(loaded.settings == AppSettings())
        #expect(loaded.settings.account.host == "github.com")
        #expect(loaded.settings.refresh.intervalMinutes == 5)
        #expect(loaded.settings.agent.label == "maintenance-agent")
        #expect(loaded.settings.agent.branchPrefix == "maintenance/")
        #expect(loaded.settings.enabledNotificationKinds.count == 3)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    @Test("saved settings come back unchanged, and the file carries the schema version")
    func roundTrip() throws {
        var settings = AppSettings()
        settings.account.host = "github.example.com"
        settings.account.credentialSource = .token
        settings.scope.excludedOwners = ["acme"]
        settings.scope.ignoredPackages = ["vite"]
        settings.refresh.intervalMinutes = 15
        settings.notifications.ciFailed = false
        settings.agent.label = "bot"
        settings.general.language = .de
        settings.general.theme = .dark
        settings.filters = ListFilter(updateTypes: [.major], origins: [.agent], securityOnly: true, text: "kern")

        #expect(store.save(settings))

        #expect(store.load() == SettingsStore.Loaded(settings: settings, problem: nil))
        #expect(try fileObject()["schema_version"] as? Int == 1)
        #expect(try fileText().contains("\"credential_source\" : \"token\""))
    }

    @Test("the file never holds a token")
    func noToken() throws {
        store.save(AppSettings())

        let text = try fileText().lowercased()
        #expect(!text.contains("token\" :") || text.contains("\"credential_source\""))
        #expect(!text.contains("password"))
        #expect(!text.contains("secret"))
        #expect(
            Set(try fileObject().keys) == [
                "schema_version", "account", "scope", "refresh", "notifications", "agent", "general", "filters",
            ])
    }

    @Test("unknown keys are preserved on write, also inside a section")
    func preservesUnknownKeys() throws {
        try write(
            """
            {"schema_version": 1, "future_feature": {"enabled": true},
             "refresh": {"interval_minutes": 10, "jitter_seconds": 7},
             "general": {"language": "de"}}
            """
        )
        var settings = store.load().settings
        #expect(settings.refresh.intervalMinutes == 10)
        #expect(settings.general.language == .de)
        settings.refresh.intervalMinutes = 20

        #expect(store.save(settings))

        let object = try fileObject()
        #expect((object["future_feature"] as? [String: Any])?["enabled"] as? Bool == true)
        let refresh = try #require(object["refresh"] as? [String: Any])
        #expect(refresh["interval_minutes"] as? Int == 20)
        #expect(refresh["jitter_seconds"] as? Int == 7)
    }

    @Test("missing keys and values this version does not know get their defaults")
    func forgiving() throws {
        try write(
            """
            {"schema_version": 1,
             "account": {"host": "  "},
             "refresh": {"interval_minutes": 0, "on_wake": "yes"},
             "general": {"language": "klingon", "theme": 7, "log_level": "trace"},
             "filters": {"update_types": ["major", "colossal"], "origins": "all"},
             "scope": "everything"}
            """
        )

        let loaded = store.load()

        #expect(loaded.problem == nil)
        #expect(loaded.settings.account.host == "github.com")
        #expect(loaded.settings.refresh.intervalMinutes == 1)
        #expect(loaded.settings.refresh.onWake)
        #expect(loaded.settings.general.language == .system)
        #expect(loaded.settings.general.theme == .system)
        #expect(loaded.settings.general.logLevel == .info)
        #expect(loaded.settings.filters == ListFilter(updateTypes: [.major]))
        #expect(loaded.settings.scope == AppSettings.ScopeSettings())
    }

    @Test("a corrupt file is reported and never overwritten", arguments: ["", "{", "not json", "[1, 2]", "\"text\""])
    func corrupt(_ content: String) throws {
        try write(content)

        let loaded = store.load()

        #expect(loaded.problem == .unreadable)
        #expect(loaded.settings == AppSettings())
        #expect(!store.save(loaded.settings))
        #expect(try fileText() == content)
    }

    @Test("a file from a newer version is left untouched and reported")
    func newerVersion() throws {
        let newer = #"{"schema_version": 3, "refresh": {"interval_minutes": 30}, "layout": "grid"}"#
        try write(newer)

        let loaded = store.load()

        #expect(loaded.problem == .newerVersion(3))
        // What this version understands is still used.
        #expect(loaded.settings.refresh.intervalMinutes == 30)
        #expect(!store.save(AppSettings()))
        #expect(try fileText() == newer)
    }

    @Test("an older file is backed up, then written in the current schema")
    func migration() throws {
        let old = #"{"refresh": {"interval_minutes": 12}, "legacy": true}"#
        try write(old)

        let loaded = store.load()

        #expect(loaded.problem == nil)
        #expect(loaded.settings.refresh.intervalMinutes == 12)
        #expect(try String(contentsOf: store.backupURL(forVersion: 0), encoding: .utf8) == old)
        let object = try fileObject()
        #expect(object["schema_version"] as? Int == 1)
        #expect(object["legacy"] as? Bool == true)
        // A second load finds a current file and makes no further backup.
        try FileManager.default.removeItem(at: store.backupURL(forVersion: 0))
        _ = store.load()
        #expect(!FileManager.default.fileExists(atPath: store.backupURL(forVersion: 0).path))
    }

    @Test("the standard location is the app's Application Support directory")
    func standardLocation() throws {
        let url = try #require(SettingsStore.standard(bundleIdentifier: "info.rinne.maintenance-watcher")).fileURL

        #expect(url.path.hasSuffix("/Library/Application Support/info.rinne.maintenance-watcher/settings.json"))
    }

    @Test("settings translate into what the core and the adapter need")
    func derived() {
        var settings = AppSettings()
        settings.refresh.intervalMinutes = 2
        settings.agent = AppSettings.Agent(label: "bot", branchPrefix: "upkeep/")
        settings.scope.ignoredRepositories = ["acme/infra"]
        settings.scope.ignoredPackages = ["vite"]
        settings.scope.excludedOwners = ["widgets-inc"]
        settings.scope.extraRepositories = ["vuejs/core", "not-a-repository", "a/b/c", "/x", "octo/"]
        settings.scope.includeForks = true
        settings.notifications.agentPrepared = false

        #expect(settings.refreshInterval == 120)
        #expect(settings.classificationRules.agentLabel == "bot")
        #expect(settings.classificationRules.agentBranchPrefix == "upkeep/")
        #expect(settings.ignoreList == IgnoreList(repositories: ["acme/infra"], packages: ["vite"]))
        #expect(settings.enabledNotificationKinds == [.securityUpdate, .ciFailed])
        let scope = settings.adapterScope
        #expect(scope.owners.isEmpty)
        #expect(scope.excludedOwners == ["widgets-inc"])
        #expect(scope.extraRepositories.map(\.fullName) == ["vuejs/core"])
        #expect(scope.extraRepositories.first?.webURL.absoluteString == "https://github.com/vuejs/core")
        #expect(scope.includeForks)
        #expect(!scope.includeArchived)
    }
}
