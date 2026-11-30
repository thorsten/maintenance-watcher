# 0005: MenuBarExtra in window style; app shell choices for M0

- Status: accepted; the choice of `MenuBarExtra` is superseded by [ADR 0014](0014-status-item-popover-and-cache.md)

## Context

The specification asks for SwiftUI with `MenuBarExtra` in window style, and AppKit only where SwiftUI cannot do what the UI section asks.

## Decision

- The menu bar item and popover are a `MenuBarExtra` with `.menuBarExtraStyle(.window)`. No `NSStatusItem`, no `NSPopover`.
- The app has no Dock icon (`LSUIElement`).
- The only AppKit call is `NSApplication.shared.terminate(nil)` behind the Quit button, because SwiftUI has no API to quit an app.
- The menu bar glyph is the SF Symbol `shippingbox` as a placeholder. The owner approves the real glyph in M3.
- The view model is an `@Observable` class on the main actor. It depends on `any PlatformAdapter` and takes counter and grouping from the core.
- The first refresh starts in the app's initialiser, so the counter is there before the popover is opened.
- View model tests run in a test bundle hosted by the app (`AppTests`). The package cannot host them, because the view model belongs to the app target.
- Builds are signed ad hoc ("Sign to Run Locally"), which needs no certificate. The hardened runtime is enabled; Xcode applies it in Release builds. Developer ID signing arrives in M5.
- User-visible text is English only in M0. German and the string catalogue arrive in M4.

## Consequences

- The right-click menu from the UI section (Refresh, Settings, Check for Updates…, Quit) is not possible with `MenuBarExtra` alone. M3 must decide whether to drop to `NSStatusItem` for it; that decision needs its own ADR.
- Until then the popover carries the Quit button.
- Not in M0, by design: opening a pull request in the browser, scheduled refresh, filters, keyboard navigation, icon states. They belong to M3 and M4.
