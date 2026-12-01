import AppKit
import Testing

@testable import MaintenanceWatcher

@Suite("Settings window")
struct SettingsWindowTests {
    @Test(
        "Command-W closes the window, with or without Caps Lock",
        arguments: [
            NSEvent.ModifierFlags.command,
            [.command, .capsLock],
        ])
    func closes(_ modifiers: NSEvent.ModifierFlags) {
        #expect(SettingsWindowShortcut.closes(modifiers: modifiers, characters: "w"))
    }

    /// Keys that are not Command-W.
    static let otherKeys: [(modifiers: NSEvent.ModifierFlags, characters: String)] = [
        (.command, "q"),
        ([.command, .shift], "w"),
        ([.command, .option], "w"),
        ([], "w"),
    ]

    @Test("other keys and other modifiers do not close it", arguments: otherKeys)
    func keeps(_ key: (modifiers: NSEvent.ModifierFlags, characters: String)) {
        #expect(!SettingsWindowShortcut.closes(modifiers: key.modifiers, characters: key.characters))
    }

    @Test("no characters do not close it")
    func noCharacters() {
        #expect(!SettingsWindowShortcut.closes(modifiers: .command, characters: nil))
    }
}
