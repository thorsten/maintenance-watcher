# 0014: AppKit status item, list interaction, schedule and cache

- Status: accepted
- Supersedes the `MenuBarExtra` part of ADR 0005.
- The cache and the error line are changed by ADR 0021.
- Settings is no longer a panel of the popover: ADR 0023.

## Context

M3 makes the app usable day to day: counter, grouped list, open in browser, manual and scheduled refresh, offline state. The UI section asks for a left click that toggles the popover and a right click that opens a menu. SwiftUI's `MenuBarExtra` cannot tell the two apart.

## Decision

- **Status item.** The menu bar item is an `NSStatusItem` with an `NSPopover` that hosts the SwiftUI popover. This is the case the specification allows AppKit for. Everything inside the popover stays SwiftUI. The right-click menu holds Refresh and Quit; Settings and Check for Updates… join it in M4 and M5. A control-click counts as a right click.
- **States.** The item shows normal, attention (a security update or failed CI is in the list), error (the last refresh failed) and refreshing, each with its own symbol and accessibility label, never by colour. The counter is hidden at zero. Each state is a variant of the glyph the owner chose (`media/`), used as a template image.
- **Rows.** A click opens the pull request in the default browser; the context menu offers Open in Browser and Copy Link. Because the click is taken, a grouped update expands through its own chevron button, not through a click on the row.
- **Links.** `LinkPolicy` in the core allows only `https` links on the configured host, without user information. The model asks it before every open and every copy. The adapter already drops pull requests that point elsewhere; this is the second line.
- **Keyboard.** Arrow keys move through the rows of groups that are not collapsed, Enter opens, Cmd+R refreshes, Esc closes. Cmd+F belongs to the filter and comes with it in M4.
- **Schedule.** `RefreshPolicy` in the core decides the delay: the interval (default five minutes, never below one), stretched to the reset time but to no more than three intervals while less than a tenth of the rate limit is left, and not before the reset after a rate-limit answer. The app refreshes at launch, after every delay and on wake from sleep. The popover says so when the schedule is stretched. The interval is fixed until Settings exist (M4).
- **Cache.** The last successful list is stored as `pull-requests.json` in `~/Library/Caches/<bundle identifier>/`, with a `schema_version`. It is shown at launch with its age, so the popover is not empty while the first refresh runs or the network is down. A corrupt or older file is discarded; a file from a newer version is left untouched and not overwritten. It holds pull request metadata only. Mock mode neither reads nor writes it.
- **Test host.** When the app only hosts its unit tests it creates no status item, no schedule and no cache.

## Consequences

- The status item, the popover's opening and closing, the right-click menu and the keyboard handling are not covered by automated tests. They are on the manual checklist.
- Not in M3, by design: filters, ignore list, settings, notifications, launch at login, localisation (all M4), signing and updates (M5).
- The cache migration rules of the specification (backup of the previous file, reporting a newer version in Diagnostics) need the Diagnostics panel and follow in M4.
