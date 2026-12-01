import AppKit
import Observation
import SwiftUI

/// The settings window: `SettingsView` in an AppKit window, created once and kept while the app runs.
///
/// The app has no Dock icon and no window of its own, so the window is brought to the front explicitly. What it
/// shows and whether it may close are the controller's; the window only carries out Save, Cancel and the close
/// question. The close button, Command-W and Escape all ask through `windowShouldClose`.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let controller: AppController
    private var window: NSWindow?

    private static let defaultSize = NSSize(width: 980, height: 680)
    private static let minimumSize = NSSize(width: 860, height: 560)
    private static let frameName = "SettingsWindow"

    /// The button chosen in the unsaved-changes sheet.
    enum UnsavedAnswer: Sendable { case save, discard, cancel }

    /// Whether the app may quit after the sheet's answer: Discard quits, Save only when it saved, Cancel never.
    nonisolated static func quitReply(for answer: UnsavedAnswer, saved: Bool) -> Bool {
        switch answer {
        case .save: saved
        case .discard: true
        case .cancel: false
        }
    }

    /// What is on the window when a quit asks.
    enum SheetOnWindow: Sendable { case none, unsavedQuestion, other }

    /// What a quit does about the window: show the question, wait for the one that is open, or give up.
    enum QuitPlan: Sendable { case ask, join, refuse }

    /// No sheet: ask. Our own question: wait for its answer. Another sheet (Add Account, a confirmation): quitting
    /// is refused, the open sheet is finished first.
    nonisolated static func quitPlan(sheet: SheetOnWindow) -> QuitPlan {
        switch sheet {
        case .none: .ask
        case .unsavedQuestion: .join
        case .other: .refuse
        }
    }

    /// The answer `applicationShouldTerminate` returns, decided before it returns: a refusal cancels at once, a
    /// question that is or comes makes AppKit wait for `reply(toApplicationShouldTerminate:)`.
    nonisolated static func terminateAnswer(for plan: QuitPlan) -> NSApplication.TerminateReply {
        switch plan {
        case .ask, .join: .terminateLater
        case .refuse: .terminateCancel
        }
    }

    /// The question this controller shows, while it is on the window.
    private var unsavedQuestion: NSAlert?

    /// Replies waiting for the sheet to end; one sheet answers every quit asked while it is open.
    private var quitReplies: [@MainActor (Bool) -> Void] = []

    init(controller: AppController) {
        self.controller = controller
        super.init()
    }

    /// Starts a draft if none exists, shows the window (creating it once), activates the app. Opening it again
    /// while it is open only brings it to the front; the draft is kept.
    func show() {
        controller.beginSettings()
        if window == nil {
            window = makeWindow()
            showTitle()
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let content = NSHostingController(
            rootView: SettingsView(
                controller: controller,
                onSave: { [weak self] in self?.save() },
                onCancel: { [weak self] in self?.cancel() }
            )
        )
        // The window, not the view's ideal size, decides the size; the view's minimum still holds.
        content.sizingOptions = [.minSize]
        let window = SettingsWindow(contentViewController: content)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.setContentSize(Self.defaultSize)
        window.contentMinSize = Self.minimumSize
        if !window.setFrameUsingName(Self.frameName) {
            window.center()
        }
        window.setFrameAutosaveName(Self.frameName)
        return window
    }

    /// The title follows the language of the app.
    private func showTitle() {
        withObservationTracking {
            window?.title = controller.strings(.settingsWindowTitle)
        } onChange: { [weak self] in
            Task { @MainActor in self?.showTitle() }
        }
    }

    // MARK: Save, cancel, close

    /// "Save": a refused draft keeps the window open on the refused account, and so does a typed token the
    /// keychain refused (the rest of the draft is applied then). A saved one closes it. Either applied draft
    /// refreshes when the change affects what is fetched, which includes a token that was stored.
    @discardableResult
    private func save() -> Bool {
        let result = controller.saveSettings()
        if result.needsRefresh {
            Task { await controller.model.refresh() }
        }
        guard result.saved else { return false }
        window?.close()
        return true
    }

    /// "Cancel" and "Discard": drop the draft and close without asking. Escape goes through `windowShouldClose`.
    private func cancel() {
        controller.discardSettings()
        window?.close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        switch controller.settingsCloseBehaviour {
        case .close:
            controller.discardSettings()
            return true
        case .ask:
            askBeforeClosing(sender)
            return false
        }
    }

    /// Quitting with unsaved settings, first half: brings the window to the front and says what the quit does
    /// about it, without answering anything. A window that cannot be made refuses.
    func planQuit() -> QuitPlan {
        if window?.isVisible != true { show() }
        guard let window else { return .refuse }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        let sheet: SheetOnWindow =
            switch window.attachedSheet {
            case nil: .none
            case let attached? where attached === unsavedQuestion?.window: .unsavedQuestion
            default: .other
            }
        return Self.quitPlan(sheet: sheet)
    }

    /// Second half, for a plan that was `ask` or `join`: `reply` is called with whether the app may quit, only
    /// when the question ends and never before this method returns. While our question is open no second one is
    /// shown. A `refuse` plan is not carried out: the delegate has already cancelled the quit.
    func carryOutQuit(_ plan: QuitPlan, reply: @escaping @MainActor (Bool) -> Void) {
        switch plan {
        case .refuse:
            return
        case .join:
            quitReplies.append(reply)
        case .ask:
            guard let window else { return }
            quitReplies.append(reply)
            askBeforeClosing(window)
        }
    }

    /// "Save" (the default), "Discard" or "Cancel", as a sheet on the window. A sheet that is open stays the only one.
    private func askBeforeClosing(_ window: NSWindow) {
        guard window.attachedSheet == nil else { return }
        let strings = controller.strings
        let alert = NSAlert()
        alert.messageText = strings(.settingsUnsavedTitle)
        alert.informativeText = strings(.settingsUnsavedText)
        alert.addButton(withTitle: strings(.actionSave))
        let discard = alert.addButton(withTitle: strings(.actionDiscard))
        discard.hasDestructiveAction = true
        let cancelButton = alert.addButton(withTitle: strings(.actionCancel))
        cancelButton.keyEquivalent = "\u{1b}"
        unsavedQuestion = alert
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            unsavedQuestion = nil
            let answer: UnsavedAnswer
            var saved = false
            switch response {
            case .alertFirstButtonReturn:
                answer = .save
                saved = save()
            case .alertSecondButtonReturn:
                answer = .discard
                cancel()
            default:
                answer = .cancel
            }
            let replies = quitReplies
            quitReplies = []
            let mayQuit = Self.quitReply(for: answer, saved: saved)
            for reply in replies { reply(mayQuit) }
        }
    }
}

/// Closes with Command-W whether or not the app's menu has a Close item: a menu bar app shows no menu of its own.
/// Escape takes the same way, so it asks when something is unsaved. While a sheet or a confirmation is shown, that
/// sheet is the key window and gets the keys; Escape that ends the composition of an input method is left alone.
private final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Only while this window has the keys: AppKit also offers a key the popover did not take to the main window.
        if isKeyWindow, attachedSheet == nil, !isComposingText,
            SettingsWindowShortcut.closes(modifiers: event.modifierFlags, characters: event.charactersIgnoringModifiers)
        {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Escape that no view handled reaches the window as `cancelOperation`.
    override func cancelOperation(_ sender: Any?) {
        guard attachedSheet == nil else { return }
        performClose(nil)
    }

    private var isComposingText: Bool {
        (firstResponder as? any NSTextInputClient)?.hasMarkedText() == true
    }
}

enum SettingsWindowShortcut {
    /// Command-W, also with Caps Lock on; not with Shift, Option or Control. Escape alone, also with Caps Lock on.
    static func closes(modifiers: NSEvent.ModifierFlags, characters: String?) -> Bool {
        let pressed = modifiers.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        switch characters?.lowercased() {
        case "w": return pressed == .command
        case "\u{1b}": return pressed.isEmpty
        default: return false
        }
    }
}
