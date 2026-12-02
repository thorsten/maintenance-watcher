import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

/// Criterion 9: a token that goes through the app is in no file and not in the Diagnostics text. The settings
/// store, the log and the list cache are the real file-backed ones, in a temporary directory; the token store
/// is in memory and the adapters are stand-ins, so no keychain, settings file, network or `gh` is touched.
@MainActor
@Suite("A token that goes through the app")
struct TokenOnDiskTests {
    private let token = "mw-test-token-7f3a9c"
    private let directory: URL
    private let adapter = SwitchableAdapter(MockData.pullRequests(now: testNow))
    private let tokens = MemoryTokenStore()

    init() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("maintenance-watcher-token-\(UUID().uuidString)")
    }

    private func makeController() -> AppController {
        let store = SettingsStore(fileURL: directory.appendingPathComponent("settings/settings.json"))
        let logger = FileLogger(
            fileURL: directory.appendingPathComponent("logs/maintenance-watcher.log"), level: .debug,
            now: { testNow })
        let cache = FileListCache(fileURL: directory.appendingPathComponent("cache/pull-requests.json"))
        let adapter = adapter
        let dependencies = AppController.Dependencies(
            settingsStore: store, tokenStore: tokens, loginItem: MemoryLoginItem(), logger: logger,
            makeAdapter: { _, _, _ in adapter })
        return AppController(dependencies: dependencies) { accounts, _ in
            PullRequestListModel(accounts: accounts, cache: cache, logger: logger, now: { testNow })
        }
    }

    /// Every file under the temporary directory, by path relative to it.
    private func files() throws -> [String: Data] {
        let manager = FileManager.default
        let paths = try #require(manager.enumerator(atPath: directory.path)).compactMap { $0 as? String }
        var found: [String: Data] = [:]
        for path in paths {
            var isDirectory: ObjCBool = false
            let url = directory.appendingPathComponent(path)
            if manager.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue {
                found[path] = try Data(contentsOf: url)
            }
        }
        return found
    }

    @Test("it is in no file, and not in the Diagnostics text with or without names")
    func tokenIsNowhere() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = makeController()

        // Saved as the settings window does: typed, then Save.
        controller.beginSettings()
        controller.draftToken = token
        controller.settingsDraft?.refresh.intervalMinutes = 15
        let saved = controller.saveSettings()
        #expect(saved.saved)
        #expect(tokens.storedToken(for: TokenKey(try #require(controller.settingsAccount(.primary)))) == token)

        // A refresh that succeeds, one that fails with .auth, and a connection test.
        await controller.model.refresh()
        await adapter.fail(with: .auth)
        await controller.model.refresh()
        await controller.testConnection(for: .primary)
        #expect(controller.model.failures.count == 1)
        #expect(controller.connection[.primary] != nil)

        // The Diagnostics text, without names and with them.
        var reports: [String] = []
        await controller.runDiagnostics()
        reports.append(try #require(controller.report).text(controller.strings))
        controller.update { $0.general.diagnosticsIncludeNames = true }
        await controller.runDiagnostics()
        reports.append(try #require(controller.report).text(controller.strings))
        controller.update { $0.general.diagnosticsIncludeNames = false }

        // The scan must not be empty: settings, log and cache all exist and have content.
        let found = try files()
        let names = found.keys.map { $0 }
        #expect(names.contains("settings/settings.json"))
        #expect(names.contains("logs/maintenance-watcher.log"))
        #expect(names.contains("cache/pull-requests.json"))
        #expect(found.values.allSatisfy { !$0.isEmpty })

        let needle = Data(token.utf8)
        for (path, data) in found {
            #expect(data.range(of: needle) == nil, "the token is in \(path)")
        }
        for report in reports {
            #expect(!report.contains(token))
            #expect(!report.isEmpty)
        }
        #expect(reports[0] != reports[1])
    }
}
