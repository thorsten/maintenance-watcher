# 0023: Settings in its own window

- Status: accepted (owner decisions of 1 December 2026 marked as such; the calls the author made are named as calls)
- Changes ADR 0014 and ADR 0015, where Settings is a panel inside the popover, and the specification's "UI" and "Settings".
- Design: [docs/superpowers/specs/2026-12-01-settings-window-design.md](../superpowers/specs/2026-12-01-settings-window-design.md). Where the two differ, this record is the truth.
- Builds on ADR 0021 (several accounts) and ADR 0022 (GitLab adapter).

## Context

Since M4, Settings was a panel inside the popover: eight groups in one scrolling column of 560 points. With several accounts on two platforms (ADR 0021, ADR 0022) it became too narrow and too dense. The owner could not set the accounts up comfortably. Each account has a form of its own, and the form did not fit beside the list of accounts.

## Decision

**Owner decisions**

- **A window with a sidebar, as System Settings has.** Six panes: Accounts, Refresh, Notifications, Agent, General, Diagnostics. A seventh area costs one sidebar row.
  - Not tabs in the toolbar: six tabs fit, but the account list with its form is cramped again under a tab.
  - Not sub-pages in the popover: the width stays, so the density stays.
- **The accounts pane is a list with the selected account's form next to it.** The form has the groups "Connection" and "Scope".
- **Save and Cancel** replace "Done". Changes are collected and applied together.

**The window**

- `SettingsWindowController` (AppKit) holds one `NSWindow` with the SwiftUI `SettingsView`. It is created at the first use and kept. It is titled "Maintenance Watcher Settings" / "Maintenance Watcher – Einstellungen", in the language of the app. Its frame is saved under the name `SettingsWindow`.
- Opened by the gear in the popover, by "Settings…" in the status item's menu and by Command-comma. SwiftUI's own Settings command is replaced so that the shortcut opens this window. Command-comma is no global shortcut: it works only while the app is active, that is while the popover or the Settings window has the focus. In the popover it is the gear's shortcut. Opening activates the app, because it has no Dock icon, and brings the window to the front. Opening it again keeps the draft.
- The popover shows the list only. `AppController.Screen` and the settings case are gone.
- "Save" is the default button. "Cancel" drops the draft and closes without asking. The close button, Command-W and Escape take one way, the window's close path: they close at once when nothing is unsaved, and with unsaved changes they ask: Save, Discard, Cancel. Command-W and Escape also work with Caps Lock on. While the add-account sheet or a confirmation is shown, Escape belongs to that sheet. Quitting the app asks in the same way (call 5).
- The sidebar is pinned open. Its toggle is removed, so a sidebar dragged shut could not come back.
- A draft that cannot be saved keeps the window open, switches to the accounts pane, selects the refused account and shows the reason under the field it is about: the host, the login, or after both for a duplicate. A saved draft closes the window and starts a refresh when the change affects what is fetched.
- The problem line for an unreadable or newer `settings.json` is shown above every pane.

**The draft**

- The draft lives in the controller: `settingsDraft` (nil while the window is closed), `settingsPane`, `hasUnsavedSettings`, `beginSettings()`, `saveSettings()`, `discardSettings()`. The window, the close question and the tests see one draft. Either the whole draft is saved or none of it.
- What the panes show and change is in the controller too: the owner names with their switches, the intervals offered, whether a typed token can be saved, whether diagnostics can run. Lines to list are in `DisplayText.swift`. Views read values and call these functions. Tests cover them.
- `hasUnsavedSettings` compares the draft with the saved settings after normalising the hosts, so an edit of a host's case alone is no change. A typed token (more than blanks) counts as unsaved too, so closing asks.
- **A change made from outside the draft while Settings is open is applied to the draft too.** That is the filter and hiding a repository or a package from the list. Without it the next Save wrote the old values back, or showed them as unsaved.
- Adding or removing an account while the draft is open keeps the saved accounts and the draft in step.
- A typed token is emptied when the selected account changes, when the pane is not Accounts, when the draft is cancelled, and when it was saved. It does not survive a closed window.
- **"Save" stores a typed token.** Pasting a token and pressing Return must not lose it. When the draft is accepted and applied and the token field is not blank, the token is saved for the selected account under its connection as just saved, so a host or platform edited in the same draft gets the token under the new key; then the field is emptied. A refused draft stores no token. If the keychain refuses the token, the settings edits stay applied, a fresh draft from the saved settings is opened, the token stays in the field, the hint "The token could not be saved to the keychain." shows, and the window stays open. "Save Token" still stores a token without closing; it stays disabled while the platform or host is edited, because it would store the token under the old connection, and the hint for that case says to save the settings first, then enter the token.

**What stays immediate**

- Adding an account, removing it (after the confirmation), saving a token, removing a token (after a confirmation that names the account; Cancel cannot undo a removal) and the update switch. Each acts on the keychain or on the account list and cannot wait for Save. The filter and the ignore actions of the list apply at once, as in ADR 0015.

**Sizes (differs from the design)**

- The default size is 980 by 680 points and the minimum 860 by 560. The design said 820 by 600 and 720 by 520. At 720 the account form got about 340 points.

**Other differences from the design**

- An account of an unknown platform shows one explanation line and no scope controls.
- The ignore lists are in the Refresh pane under "Ignored" (call 1 of the design).
- Every text field has a placeholder, and the token field has a visible border. Empty fields were hard to see.
- The button that copies the diagnostics report keeps its old text "Copy as Text".
- Applying a change of "Include owner and repository names" drops the stored diagnostics report, so "Copy as Text" cannot hand out names that were just switched off. The checks are run again by hand.
- The list editors (extra repositories, ignored repositories, ignored packages) are at least about eight lines (170 points) high; they do not grow with the window.

**Calls made by the author, not decided by the owner**

1. The ignore lists belong to "Refresh", because they are global and not part of an account.
2. Save closes the window. There is no separate Apply.
3. Closing with unsaved changes asks, also by Escape; Cancel discards without asking. (After the review: Escape used to discard without asking, while the old panel applied the changes on Escape. Asking loses nothing either way.)
4. The sizes above, found by looking at the form.
5. Quitting with unsaved changes asks like closing does (Save, Discard, Cancel); Cancel, or a Save that is refused, keeps the app running. While another sheet is open on the Settings window (Add Account, a confirmation), a quit is refused at once and that sheet is left alone: the app answers AppKit with `.terminateCancel` before it returns, and only a question that is shown or joined makes it wait for `reply(toApplicationShouldTerminate:)`. A stored token refreshes the list, since the account can be read now.

## Consequences

- The window is AppKit code that the tests do not cover: the front-most order, Command-comma, the close question, the way Escape reaches the close path, the pinned sidebar, the saved frame. The decisions behind them are tested: whether to ask (`settingsCloseBehaviour`) and which keys close (`SettingsWindowShortcut`). The manual checklist covers it. Nobody has tried these by hand yet, so the checklist steps are the acceptance of this change.
- Not tried yet: Command-comma in an app without a Dock icon; the window coming to the front from another app; Escape while a multi-line field has the focus; the colour of the selected sidebar row; the minimum size in German.
- The window is kept in memory after it is closed. It costs a little and keeps the frame and the state of the views.
- Nothing changed in `settings.json`, the keychain, the cache or the adapters. No setting was added, removed or given another default.
- Logic that the old panel held in its views is now in the controller or in `DisplayText.swift`, with tests.
