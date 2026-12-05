import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

/// A save must not lose what this version did not read from the account list.
@Suite("settings.json: the account list")
struct SettingsStoreAccountTests {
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

    private func fileObject() throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: store.fileURL)) as? [String: Any])
    }

    private func accountEntries() throws -> [[String: Any]] {
        try #require(try fileObject()["accounts"] as? [[String: Any]])
    }

    @Test("unknown keys inside an account are preserved on write")
    func preservesUnknownAccountKeys() throws {
        try write(
            """
            {"schema_version": 2, "accounts": [
              {"id": "a", "platform": "github", "host": "github.com", "future_key": 7,
               "scope": {"include_forks": true, "future_scope_key": "kept"}},
              {"id": "b", "platform": "gitlab", "host": "gitlab.example.com", "note": "mine"}]}
            """
        )
        var settings = store.load().settings
        settings.accounts[1].login = "work"

        #expect(store.save(settings))

        let entries = try accountEntries()
        #expect(entries.map { $0["id"] as? String } == ["a", "b"])
        #expect(entries[0]["future_key"] as? Int == 7)
        #expect((entries[0]["scope"] as? [String: Any])?["future_scope_key"] as? String == "kept")
        #expect((entries[0]["scope"] as? [String: Any])?["include_forks"] as? Bool == true)
        #expect(entries[1]["note"] as? String == "mine")
        #expect(entries[1]["login"] as? String == "work")
    }

    @Test("an entry this version left out is not lost on write: without an id, a duplicate, not an object")
    func preservesUnreadAccountEntries() throws {
        try write(
            """
            {"schema_version": 2, "accounts": [
              {"id": "a", "platform": "github", "host": "github.com"},
              {"platform": "github", "host": "ghe.example.com", "login": "no-id"},
              {"id": "twin", "platform": "github", "host": "github.com"},
              "not an account"]}
            """
        )
        let loaded = store.load()
        // Reading says how many entries it left out; that is no problem that stops a save.
        #expect(loaded.problem == nil)
        #expect(loaded.ignoredAccountEntries == 3)
        var settings = loaded.settings
        #expect(settings.accounts.map(\.id) == [AccountID("a")])
        settings.refresh.intervalMinutes = 10

        #expect(store.save(settings))
        #expect(store.save(settings))

        let entries = try #require(try fileObject()["accounts"] as? [Any])
        #expect(entries.count == 4)
        #expect((entries[0] as? [String: Any])?["id"] as? String == "a")
        #expect((entries[1] as? [String: Any])?["login"] as? String == "no-id")
        #expect((entries[2] as? [String: Any])?["id"] as? String == "twin")
        #expect(entries[3] as? String == "not an account")
        // What was left out stays left out.
        #expect(store.load().settings.accounts.map(\.id) == [AccountID("a")])
    }

    @Test("an account the owner removed leaves the file")
    func removedAccountLeavesTheFile() throws {
        try write(
            """
            {"schema_version": 2, "accounts": [
              {"id": "a", "platform": "github", "host": "github.com"},
              {"id": "b", "platform": "gitlab", "host": "gitlab.example.com", "note": "mine"}]}
            """
        )
        var settings = store.load().settings
        settings.accounts.removeAll { $0.id == AccountID("b") }

        #expect(store.save(settings))

        #expect(try accountEntries().map { $0["id"] as? String } == ["a"])
    }
}
