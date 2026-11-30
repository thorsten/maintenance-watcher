import AppKit
import Observation
import SwiftUI

/// The menu bar item: glyph and counter, a popover on left click, a menu on right click.
///
/// AppKit is used here because SwiftUI's `MenuBarExtra` cannot tell a right click from a left click
/// (ADR 0014).
@MainActor
final class StatusItemController: NSObject {
    private let model: PullRequestListModel
    private let statusItem: NSStatusItem
    private let popover = NSPopover()

    init(model: PullRequestListModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(
            rootView: PopoverView(model: model, close: { [weak self] in self?.popover.performClose(nil) })
        )

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
        }
        update()
        observe()
    }

    /// Redraws the item whenever something it shows changes.
    private func observe() {
        withObservationTracking {
            _ = model.counter
            _ = model.status
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.update()
                self?.observe()
            }
        }
    }

    private func update() {
        guard let button = statusItem.button else { return }
        let appearance = StatusItemAppearance(status: model.status, counter: model.counter)
        let image = NSImage(named: appearance.imageName)
        image?.isTemplate = true
        image?.size = NSSize(width: 18, height: 18)
        button.image = image
        button.title = appearance.title
        button.setAccessibilityLabel(appearance.accessibilityLabel)
        button.toolTip = appearance.accessibilityLabel
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // A menu bar app is not active by default; without this the popover gets no key presses.
            NSApp.activate()
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        let refresh = NSMenuItem(title: "Refresh", action: #selector(refresh), keyEquivalent: "r")
        refresh.target = self
        refresh.isEnabled = !model.isRefreshing
        menu.addItem(refresh)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Maintenance Watcher", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        // Assigning the menu only for this click keeps the left click free for the popover.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func refresh() {
        Task { await model.refresh() }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

/// What the menu bar item looks like for a state. Each state has its own variant of the glyph
/// (`media/glyph*.svg`); none is told apart by colour.
struct StatusItemAppearance: Equatable {
    /// The name of a template image in the asset catalogue.
    let imageName: String
    /// The counter; empty when it is zero (F5).
    let title: String
    let accessibilityLabel: String

    init(status: MenuBarStatus, counter: Int) {
        title = counter > 0 ? "\(counter)" : ""
        let review = counter > 0 ? ", \(counter) to review" : ""
        switch status {
        case .normal:
            imageName = "Glyph"
            accessibilityLabel = "Maintenance Watcher\(review)"
        case .attention:
            imageName = "GlyphAttention"
            accessibilityLabel = "Maintenance Watcher\(review), needs attention"
        case .error:
            imageName = "GlyphError"
            accessibilityLabel = "Maintenance Watcher\(review), last refresh failed"
        case .refreshing:
            imageName = "GlyphRefreshing"
            accessibilityLabel = "Maintenance Watcher\(review), refreshing"
        }
    }
}
