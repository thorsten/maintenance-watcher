# Settings window

- Date: 1 December 2026
- Status: direction approved by the owner on 1 December 2026 (sidebar window, accounts as list with detail, Save and Cancel); the details below marked as calls are the author's

## Intent

Settings is a panel inside the popover today: eight groups in one narrow scrolling column of 560 points. With several accounts and two platforms it has become too small and too dense; the owner cannot set things up comfortably. Settings moves into its own, larger window that gives every group room.

## Goals

- A real window, about 820 by 600 points, resizable, with a sidebar and one pane per area.
- Every setting that exists today is still there, with the same behaviour, checks and texts.
- The accounts pane shows the accounts as a list and the selected account's form next to it.
- Changes are collected and applied together with "Save"; "Cancel" discards them.
- The popover shows the list only.

## Non-goals

- No new setting, no changed default, no change to `settings.json`, the keychain or the adapters.
- No change to what Diagnostics checks or reports.
- No search field, no toolbar, no per-pane undo.

## Anti-goals

- Logic in views. Decisions stay in the controller, with tests.
- A setting that is applied half: either the whole draft is saved or none of it.
- A typed token that survives a cancel, a pane change to another account, or a closed window.
- A refresh per keystroke.

## Constraints

- The rules of `AGENTS.md` hold: views contain no logic, every UI state has a preview backed by the mock adapter, every text has an `L10n` key in English and German, repository content is shown with `Text(verbatim:)`, tokens never reach the UI.
- The app has no Dock icon (`LSUIElement`). A window must be brought to the front explicitly.
- SwiftLint limits (file 400 lines, type body 250, function body 50).

## Approaches

- **A. A window with a sidebar**, as System Settings has. Each area gets the whole detail side; the accounts pane nests a list and a form; a seventh area (a third platform) costs one sidebar row.
- **B. A window with tabs in the toolbar.** Six tabs fit, but the accounts list with its form is cramped again under a tab, and the tab row does not grow well.
- **C. Stay in the popover, split into sub-pages.** The width stays, so the density stays.

The owner chose **A**.

## Design

### Window

- One window, titled "Maintenance Watcher Settings" / "Maintenance Watcher – Einstellungen". Default size 820 by 600, minimum 720 by 520, resizable; its frame is remembered between launches.
- Opened by the gear in the popover, by "Settings" in the status item's menu, and by Command-comma while the popover or the window has the focus. Opening closes the popover, activates the app and brings the window to the front. Opening it again while it is open only brings it to the front; the draft is kept.
- Escape and "Cancel" close it and discard the draft. Command-W and the close button do the same when nothing was changed; with unsaved changes the window asks: "Save", "Discard", "Cancel".
- "Save" (the default button, Return) checks the draft as "Done" does today. A draft that cannot be saved keeps the window open, switches to the accounts pane, selects the refused account and shows the reason. A saved draft closes the window and starts a refresh when the change affects what is fetched.

### Sidebar and panes

| Area | Content (all existing settings) |
| --- | --- |
| Accounts | Left: the account list with add and remove. Right, for the selected account: group "Connection" (platform, host, login, credential source and `gh` path for GitHub, token field with save and remove, the hints, Test Connection with its result) and group "Scope" (owner switches with "Load Owners", extra repositories, forks, archived). An account of an unknown platform shows a line that this version cannot use it. |
| Refresh | Group "Schedule": interval, refresh on wake. Group "Hidden": ignored repositories, ignored packages. |
| Notifications | The three switches. |
| Agent | Label and branch prefix, with one line that explains what they are for. |
| General | Language, theme, launch at login, update check, log level. |
| Diagnostics | "Run diagnostics", "Copy report", the names switch, and the report per account in the full width. |

- Panes use grouped forms with labelled rows; multi-line lists (extra repositories, ignore lists) are at least five lines high and grow with the window.
- The problem line for a broken or newer settings file is shown above the panes, in every pane.
- Adding an account happens in the accounts pane: plus adds a new account row and selects it, with platform, host and login asked in a small sheet as today's add form does; the account is saved at once, as today. Minus removes the selected account after the existing confirmation, at once, as today. A token is saved to the keychain at once, as today. Everything else waits for "Save".

### Controller

The draft moves from the view's state into the controller, so that the window, the close question and the tests see one draft:

- `settingsDraft: AppSettings?` (nil while the window is closed), `settingsPane` (the selected area), `hasUnsavedSettings`.
- `beginSettings()`, `saveSettings() -> Bool`, `discardSettings()`.
- `AppController.Screen` and the settings case of the popover go away.

### What the owner sees that is new

Besides the layout: the buttons "Save" and "Cancel" instead of "Done", the question on closing with unsaved changes, and the sidebar names.

## Testing

- Controller, test-first: begin copies the settings; save applies, clears the draft and reports whether a refresh is needed; a refused draft stays open on the accounts pane with the account selected and the reason set; discard drops the draft, the typed token and the refusal; unsaved-changes detection (also after adding or removing an account while the draft is open: the saved accounts and the draft stay in step); selecting another account clears the typed token (existing rule).
- Every pane has previews: English, German, a GitHub account, a GitLab account, an unknown platform, the refusal, the settings problem line, Diagnostics with a report.
- The window itself (AppKit) is not unit-tested; it is in the manual checklist.

## Documentation

- ADR 0023 (settings in a window; replaces the panel of the popover from M4), `docs/SPEC.md` ("Menu bar and popover", "Settings"), `docs/MANUAL-CHECKLIST.md` (the settings steps name the window; new steps for open, close with unsaved changes, resize, Command-comma), `README.md` and `docs/TROUBLESHOOTING.md` where they say where Settings is.

## Calls made by the author, not decided by the owner

1. The ignore lists move into the "Refresh" area under "Hidden", because they are global and not part of an account.
2. "Save" closes the window; there is no separate "Apply".
3. Closing with unsaved changes asks; Escape and "Cancel" discard without asking.
4. Adding and removing an account and saving a token stay immediate, as today.
5. Sizes: 820 by 600 by default, 720 by 520 at least.
6. The draft lives in the controller.
