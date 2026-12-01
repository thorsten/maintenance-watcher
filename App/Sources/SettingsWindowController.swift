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
    /// refreshes when the change affects what is fetched.
    private func save() {
        let result = controller.saveSettings()
        if result.needsRefresh {
            Task { await controller.model.refresh() }
        }
        guard result.saved else { return }
        window?.close()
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

    /// "Save" (the default), "Discard" or "Cancel", as a sheet on the window.
    private func askBeforeClosing(_ window: NSWindow) {
        guard window.attachedSheet == nil else { return }
        let strings = controller.strings
        let alert = NSAlert()
        alert.messageText = strings(.settingsUnsavedTitle)
        alert.informativeText = strings(.settingsUnsavedText)
        alert.addButton(withTitle: strings(.actionSave))
        let discard = alert.addButton(withTitle: strings(.actionDiscard))
        discard.hasDestructiveAction = true
        let cancel = alert.addButton(withTitle: strings(.actionCancel))
        cancel.keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { [weak self] response in
            switch response {
            case .alertFirstButtonReturn: self?.save()
            case .alertSecondButtonReturn: self?.cancel()
            default: break
            }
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
