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

    @Test(
        "Escape asks the window to close, with or without Caps Lock",
        arguments: [
            NSEvent.ModifierFlags(),
            .capsLock,
        ])
    func escapeCloses(_ modifiers: NSEvent.ModifierFlags) {
        #expect(SettingsWindowShortcut.closes(modifiers: modifiers, characters: "\u{1b}"))
    }

    @Test(
        "Escape with a modifier does not close it",
        arguments: [
            NSEvent.ModifierFlags.command,
            .shift,
            .option,
            .control,
        ])
    func escapeWithModifierKeeps(_ modifiers: NSEvent.ModifierFlags) {
        #expect(!SettingsWindowShortcut.closes(modifiers: modifiers, characters: "\u{1b}"))
    }

    @Test(
        "quitting: Save quits only when it saved, Discard quits, Cancel stays",
        arguments: [
            (SettingsWindowController.UnsavedAnswer.save, true, true),
            (.save, false, false),
            (.discard, true, true),
            (.discard, false, true),
            (.cancel, true, false),
            (.cancel, false, false),
        ])
    func quitReply(answer: SettingsWindowController.UnsavedAnswer, saved: Bool, expected: Bool) {
        #expect(SettingsWindowController.quitReply(for: answer, saved: saved) == expected)
    }

    @Test(
        "quitting: ask without a sheet, join our own question, refuse while another sheet is open",
        arguments: [
            (SettingsWindowController.SheetOnWindow.none, SettingsWindowController.QuitPlan.ask),
            (.unsavedQuestion, .join),
            (.other, .refuse),
        ])
    func quitPlan(sheet: SettingsWindowController.SheetOnWindow, expected: SettingsWindowController.QuitPlan) {
        #expect(SettingsWindowController.quitPlan(sheet: sheet) == expected)
    }

    @Test(
        "quitting: AppKit is answered at once with cancel for a refusal, and told to wait when a question is or comes",
        arguments: [
            (SettingsWindowController.QuitPlan.ask, NSApplication.TerminateReply.terminateLater),
            (.join, .terminateLater),
            (.refuse, .terminateCancel),
        ])
    func terminateAnswer(plan: SettingsWindowController.QuitPlan, expected: NSApplication.TerminateReply) {
        #expect(SettingsWindowController.terminateAnswer(for: plan) == expected)
    }
}
