# Settings Window Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Settings moves from a panel inside the popover into its own resizable window with a sidebar and one pane per area.

**Architecture:** The settings draft moves from the view's state into `AppController`, so that the window, its close question and the tests share one draft. New SwiftUI views (a split view with six panes) replace `SettingsScreen` and its extensions; an AppKit window controller hosts them. No setting, check, text of an existing control, file format or adapter changes.

**Tech Stack:** Swift 6, SwiftUI (`NavigationSplitView`, grouped `Form`), AppKit (`NSWindow`, `NSHostingController`), Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-01-settings-window-design.md`

## Global Constraints

- Every setting that exists today is still there with the same behaviour, checks and texts. Nothing in `Packages/`, `settings.json`, the keychain layout or the adapters changes.
- Views contain no logic: a view reads values and calls controller functions. Every decision (can it be saved, is something unsaved, which pane and account to show after a refusal) is in the controller with a test.
- Every UI state has a preview backed by the mock adapter. Every text has an `L10n` key in English and German (`App/Sources/Localization/L10n.swift`, both `Localizable.strings`); new keys go next to related ones.
- Repository content (owner names, project paths, error messages from a platform) is shown with `Text(verbatim:)`. A token is never shown; the token field is a `SecureField` bound to the controller's `draftToken`.
- A typed token never survives a cancel, a change of the selected account, or a closed window.
- Either the whole draft is saved or none of it. No refresh per keystroke.
- SwiftLint limits: line 120, function body 50, type body 250, file 400, identifiers 3 to 40 characters.
- No test touches the real keychain, the settings file, login items, the notification centre or `gh`; `AppTests/TestSupport.swift` has the doubles.
- New files in `App` or `AppTests` need `xcodegen generate`. App tests run without `-quiet`.
- After every task `scripts/check.sh` ends with `All checks passed.`
- Conventional Commits, subject at most 72 characters, no `Co-Authored-By` trailer. Never push, never tag. `CHANGELOG.md` is not edited by hand.

## Review Focus

1. **Accounts change while a draft is open.** Plus, minus and "Save Token" apply at once while other edits wait in the draft. Expected: after adding or removing an account the draft has the same accounts as the saved settings plus the pending edits of the others, nothing pending is lost, and "unsaved" is not reported for the add or remove itself. Test in Task 1.
2. **A refused draft.** An account edited into a duplicate or an invalid host. Expected: nothing is saved, the window stays open, the accounts pane and that account are selected, the reason shows. Test in Task 1.
3. **The typed token.** Typed for account A, then account B selected, the pane changed, cancel pressed, or the window closed. Expected: the field is empty afterwards in every case and nothing was stored. Test in Task 1.
4. **Opening twice.** The window is open with edits and "Settings" is chosen again. Expected: the same window comes to the front and the edits are still there. Test in Task 1 (`beginSettings` keeps an existing draft).
5. **Long and foreign text.** A host of 60 characters, twenty owners, an error message of three lines from a platform, German labels. Expected: rows wrap or scroll, nothing is cut without an ellipsis or overlaps, the window keeps its minimum size. Previews in Task 2.

---

### Task 1: The settings draft in the controller

**Files:**
- Create: `App/Sources/AppController+Settings.swift`
- Modify: `App/Sources/AppController.swift`, `App/Sources/AppController+Accounts.swift`, `App/Sources/Views/SettingsScreen.swift`, `App/Sources/Views/AccountsSection.swift`, `App/Sources/Views/DiagnosticsSection.swift` (the old views keep working on the controller's draft until Task 3 removes them)
- Test: create `AppTests/AppControllerTests+Settings.swift`

**Interfaces:**
- Consumes: `acceptsEdits(in:)`, `apply(_:) -> Bool`, `refusal(in:)`, `accounts(keepingEditsOf:)`, `addAccount`, `removeAccount`, `selectedAccount`, `draftToken`, `accountRefusal` (all exist).
- Produces:

```swift
enum SettingsPane: String, CaseIterable, Identifiable { case accounts, refresh, notifications, agent, general, diagnostics }

extension AppController {
    // Stored in AppController: var settingsDraft: AppSettings?  (nil while Settings is closed)
    //                          var settingsPane = SettingsPane.accounts
    /// True while Settings is open and the draft differs from the saved settings.
    var hasUnsavedSettings: Bool { get }
    /// Starts a draft from the saved settings; keeps an existing draft.
    func beginSettings()
    /// Applies the draft. False when an account cannot be saved: the draft stays, the accounts pane and that
    /// account are selected, `accountRefusal` holds the reason. True: the draft is gone, the typed token and
    /// the refusal are cleared, and `needsRefresh` says whether the caller should refresh.
    func saveSettings() -> (saved: Bool, needsRefresh: Bool)
    /// Drops the draft, the typed token and the refusal.
    func discardSettings()
    /// The draft of the selected account, for the form; edits go into `settingsDraft`.
    func editSelectedAccount(_ change: (inout AppSettings.Account) -> Void)
}
```

- [ ] **Step 1: Write the failing tests** (suite "Settings draft"), with the controller built as the other `AppControllerTests` build it:
  - `beginSettings` copies the saved settings into `settingsDraft`; called again after an edit it keeps the edit (Review Focus 4).
  - `hasUnsavedSettings` is false after `beginSettings`, true after an edit of the interval, false again when the edit is undone, false while no draft exists.
  - `saveSettings` with a changed interval: saved, the settings store holds the new value, `settingsDraft == nil`, `needsRefresh == false`. With a changed host of an account: `needsRefresh == true`.
  - Review Focus 2: a draft whose second account was edited into the host and login of the first: `saveSettings().saved == false`, the store is unchanged, `settingsDraft` still holds the edit, `settingsPane == .accounts` (set it to `.general` before), `selectedAccount` is the second account, `accountRefusal == .duplicate`. The same for an invalid host (`.invalidHost`).
  - `discardSettings` after edits and a typed token: no draft, `draftToken == ""`, `accountRefusal == nil`, the store unchanged.
  - Review Focus 3: with a typed token, each of these empties `draftToken` and stores nothing: selecting another account, `discardSettings()`, `saveSettings()` that succeeds. (Changing `settingsPane` away from `.accounts` also empties it.)
  - Review Focus 1: with a draft that changed the interval and the login of account A, `addAccount(platform: .gitLab, host: "gitlab.example.com", login: "")` leaves the draft with the new account appended, the changed interval and A's changed login; `hasUnsavedSettings` is true because of the two edits. With an untouched draft, adding an account leaves `hasUnsavedSettings` false. The same two cases for `removeAccount`. Removing the account that has pending edits drops those edits without a crash.
  - `editSelectedAccount` changes only the selected account in the draft and does nothing without a draft.

- [ ] **Step 2: Run the app tests.** Expected: the new suite fails to build.

- [ ] **Step 3: Implement.** `addAccount` and `removeAccount` bring an open draft in step through the existing `accounts(keepingEditsOf:)`. Change `SettingsScreen`, `AccountsSection` and `DiagnosticsSection` to read and write `controller.settingsDraft` instead of their own `@State` draft (the popover's settings button calls `beginSettings()`, "Done" calls `saveSettings()`), so the app still works after this task. Their previews keep working.

- [ ] **Step 4: Run `xcodegen generate` and `scripts/check.sh`.** Expected: `All checks passed.`

- [ ] **Step 5: Commit.** `refactor(app): keep the settings draft in the controller`

---

### Task 2: The settings views

**Files:**
- Create: `App/Sources/Views/Settings/SettingsView.swift` (split view, sidebar, problem line, Save and Cancel bar), `AccountsPane.swift` (list and add sheet), `AccountDetail.swift` (connection and scope groups), `RefreshPane.swift`, `NotificationsPane.swift`, `AgentPane.swift`, `GeneralPane.swift`, `DiagnosticsPane.swift`, `SettingsControls.swift` (shared rows: labelled field, list editor, hint)
- Modify: `App/Sources/Localization/L10n.swift`, both `Localizable.strings`, `App/Sources/Previews/PreviewSupport.swift`, `App/Sources/Views/DisplayText.swift` (pane titles and symbols as small pure functions)
- Test: `AppTests/LocalizationTests.swift`, `AppTests/DisplayTextTests.swift`

**Interfaces:**
- Consumes: Task 1's draft API; every existing controller function the old views call (`saveDraftToken`, `removeToken`, `hasToken`, `needsTokenAgain`, `hostEdited`, `connectionEdited`, `testConnection`, `loadOwners`, `owners`, `connection`, `tokenCanWrite`, `tokenSaveFailed`, `loginItemFailed`, `updatesAvailable`, `settingsProblem`, the diagnostics functions used by `DiagnosticsSection`).
- Produces: `struct SettingsView: View { init(controller: AppController, onSave: @escaping () -> Void, onCancel: @escaping () -> Void) }`. The view calls `onSave` and `onCancel` and decides nothing itself; Task 3 passes the window's actions.
- New `L10n` keys with these texts (English / German):
  - `settingsPaneAccounts` "Accounts" / "Konten"; `settingsPaneRefresh` "Refresh" / "Abruf"; `settingsPaneNotifications` "Notifications" / "Mitteilungen"; `settingsPaneAgent` "Agent" / "Agent"; `settingsPaneGeneral` "General" / "Allgemein"; `settingsPaneDiagnostics` "Diagnostics" / "Diagnose"
  - `settingsGroupConnection` "Connection" / "Verbindung"; `settingsGroupScope` "Scope" / "Umfang"; `settingsGroupSchedule` "Schedule" / "Zeitplan"; `settingsGroupHidden` "Hidden" / "Ausgeblendet"
  - `actionSave` "Save" / "Sichern"; `actionCancel` "Cancel" / "Abbrechen"
  - `agentExplanation` "A pull request with this label, or on a branch with this prefix, counts as prepared by your maintenance agent." / "Ein Pull Request mit diesem Label oder auf einem Branch mit diesem Präfix gilt als von deinem Wartungs-Agenten vorbereitet."
  - `accountUnknownPlatform` "This version cannot use an account of this platform. It is kept in the settings file." / "Diese Version kann ein Konto dieser Plattform nicht verwenden. Es bleibt in der Einstellungsdatei erhalten."
  - Reuse an existing key wherever one already has the wanted text; do not duplicate.

- [ ] **Step 1: Write the failing tests.** Every new key has both texts, exactly as above. `SettingsPane.title(strings)` returns the pane names in both languages; `SettingsPane.symbolName` returns an SF Symbol name for each case (`person.2`, `arrow.clockwise`, `bell`, `wand.and.sparkles`, `gearshape`, `stethoscope`).

- [ ] **Step 2: Run the app tests.** Expected: the new tests fail.

- [ ] **Step 3: Build the views.**
  - `SettingsView`: `NavigationSplitView` with the six panes in the sidebar bound to `controller.settingsPane`; the detail shows the pane; above it the settings problem line when `controller.settingsProblem` is set; below it a bar with "Cancel" (Escape) and "Save" (default action) on the right. Minimum size 720 by 520.
  - Panes other than accounts and diagnostics: `Form` with `.formStyle(.grouped)`, one `Section` per group of the spec's table, every existing control with its existing label key and binding into `controller.settingsDraft`.
  - `AccountsPane`: left a `List` of the draft's accounts (display name with `Text(verbatim:)`, a mark for an unknown platform), selection bound to `controller.selectedAccount`, plus and minus under it; minus is disabled when `!controller.canRemoveAccounts` and asks before removing as the old section does; plus opens a sheet with platform, host and login and calls `addAccount(platform:host:login:)`, showing a refusal as the old add form does. Right: `AccountDetail`.
  - `AccountDetail`: the groups "Connection" and "Scope" with exactly the controls, enabling rules, hints and order of today's `accountControls` and `scope` in `SettingsSections.swift` (without the two ignore lists, which are in `RefreshPane`). For an unknown platform: only the `accountUnknownPlatform` line.
  - List editors (extra repositories, ignored repositories, ignored packages) are at least five lines high.
  - `DiagnosticsPane`: what `DiagnosticsSection` shows, in the full width, the report scrolling inside the pane.
  - No view holds a draft of its own or compares platforms; it shows fields by `usesCLI` and `knownPlatform` as today.

- [ ] **Step 4: Add previews** (window size 820 by 600, mock adapter): each pane in English; the accounts pane also in German, with a GitLab account selected, with an unknown platform selected, with a refusal, with the add sheet's content, and with Review Focus 5's long values (a 60-character host, twenty owners, a three-line connection failure); the settings problem line; Diagnostics with a report for a GitHub and a GitLab account. Reuse the helpers in `PreviewSupport.swift`.

- [ ] **Step 5: Run `xcodegen generate` and `scripts/check.sh`.** Expected: `All checks passed.` (the old settings views still exist and are still used by the popover).

- [ ] **Step 6: Commit.** `feat(app): add the settings views for a window`

---

### Task 3: The window, and the popover without settings

**Files:**
- Create: `App/Sources/SettingsWindowController.swift`
- Modify: `App/Sources/StatusItemController.swift`, `App/Sources/MaintenanceWatcherApp.swift`, `App/Sources/AppController.swift` (remove `Screen`), `App/Sources/Views/PopoverView.swift`, `App/Sources/Views/PopoverLayout.swift` (comment), `App/Sources/Previews/PreviewSupport.swift`, `App/Sources/Localization/L10n.swift`, both `Localizable.strings`
- Delete: `App/Sources/Views/SettingsScreen.swift`, `SettingsSections.swift`, `AccountsSection.swift`, `DiagnosticsSection.swift` (move the small `Section` helper or drop it if unused)
- Test: `AppTests/AppControllerTests+Settings.swift`, `AppTests/LocalizationTests.swift`; adjust tests and previews that used `screen: .settings`

**Interfaces:**
- Consumes: `SettingsView(controller:onSave:onCancel:)`, the draft API of Task 1.
- Produces:

```swift
@MainActor final class SettingsWindowController: NSObject, NSWindowDelegate {
    init(controller: AppController)
    /// Starts a draft if none exists, shows the window (creating it once), activates the app.
    func show()
}
extension AppController {
    /// What the window does when it is asked to close.
    enum SettingsClose: Equatable { case close, ask }
    var settingsCloseBehaviour: SettingsClose { get }   // .ask while hasUnsavedSettings
    /// Set by the app to open the window; the popover's gear and the menu call it.
    var openSettings: () -> Void { get set }
}
```

- New `L10n` keys: `settingsWindowTitle` "Maintenance Watcher Settings" / "Maintenance Watcher – Einstellungen"; `settingsUnsavedTitle` "Save the changes to the settings?" / "Änderungen an den Einstellungen sichern?"; `settingsUnsavedText` "If you do not save, your changes are lost." / "Ohne Sichern gehen deine Änderungen verloren."; `actionDiscard` "Discard" / "Verwerfen".

- [ ] **Step 1: Write the failing tests.** `settingsCloseBehaviour` is `.close` without a draft and with an untouched draft, `.ask` after an edit. The new keys have both texts. The popover has no settings screen any more: tests that set `controller.screen` are changed to the list or removed with their subject.

- [ ] **Step 2: Run the app tests.** Expected: the new tests fail.

- [ ] **Step 3: Implement the window.**
  - `NSWindow` with title bar, close, miniaturise and resize; content `NSHostingController(rootView: SettingsView(...))`; content size 820 by 600, minimum 720 by 520; `setFrameAutosaveName("SettingsWindow")`; centred on first use; `isReleasedWhenClosed = false`; the title from `settingsWindowTitle` (updated when the language changes).
  - `show()`: `controller.beginSettings()`, `NSApp.activate()`, `makeKeyAndOrderFront`.
  - Save (from the view): `let result = controller.saveSettings()`; when saved, close the window and, when `needsRefresh`, start `controller.model.refresh()` in a task.
  - Cancel and Escape: `controller.discardSettings()`, close.
  - `windowShouldClose`: `.close` discards and closes; `.ask` shows an alert sheet on the window with "Save" (default), "Discard" and "Cancel"; "Save" behaves like the Save button (a refused draft keeps the window open), "Discard" discards and closes, "Cancel" keeps the window.
  - Quitting the app with the window open discards the draft without asking.
  - `StatusItemController.openSettings` closes the popover and calls `controller.openSettings()`; the gear in `PopoverView` does the same; Command-comma in the popover and in the window opens it (a keyboard shortcut on the gear button, and the app's menu if one exists).
  - `MaintenanceWatcherApp` creates the window controller for the live and the mock controller and sets `controller.openSettings`.

- [ ] **Step 4: Remove the old settings panel.** Delete the four old view files and `AppController.Screen`; the popover shows the list only. Move previews that still matter to the new views; delete the rest. No dead `L10n` key stays: remove keys that nothing uses any more (for example the old "Done" if unused) from the enum and both `.strings` files.

- [ ] **Step 5: Run `xcodegen generate` and `scripts/check.sh`.** Expected: `All checks passed.`

- [ ] **Step 6: Launch once in mock mode and look.** Build, then `open -n "build/DerivedData/Build/Products/Debug/Maintenance Watcher.app" --args --mock`; confirm with `pgrep -f "Maintenance Watcher"` that it runs and that the log shows no crash; quit it again (`pkill -f "Maintenance Watcher.app/Contents/MacOS"`). You cannot click the status item from here; say in the report what was and was not seen.

- [ ] **Step 7: Commit.** `feat(app): open Settings in its own window`

---

### Task 4: Documentation

**Files:**
- Create: `docs/adr/0023-settings-window.md`; modify `docs/adr/README.md`
- Modify: `docs/SPEC.md`, `docs/MANUAL-CHECKLIST.md`, `README.md`, `docs/TROUBLESHOOTING.md`, `AGENTS.md` (only where they say where Settings is or name its controls)

**Interfaces:**
- Consumes: the code as built by Tasks 1 to 3 (read it and the report files; describe the code).

- [ ] **Step 1: Write ADR 0023** in the form of ADR 0021: context (the panel in the popover from M4, ADR 0014 and 0015, grew too dense with several accounts and platforms); decision (a window with a sidebar and six panes, the draft in the controller, Save and Cancel, the close question, what stays immediate: adding and removing an account, saving a token, the update switch); why not tabs, why not sub-pages in the popover; consequences (an AppKit window controller that tests do not cover, the manual checklist covers it; the popover is the list only). Add a note to ADR 0014 or 0015 where it says Settings is a panel in the popover, pointing to 0023, as earlier ADRs were annotated.

- [ ] **Step 2: Update `docs/SPEC.md`**: "One popover carries the whole product; Settings is a panel inside it" and the "Settings" section describe the window, its panes and Save and Cancel.

- [ ] **Step 3: Update `docs/MANUAL-CHECKLIST.md`**: every step that opens or uses Settings names the window and its pane; add steps: open by gear, by menu and by Command-comma; the window comes to the front though the app has no Dock icon; open twice keeps edits; Cancel and Escape discard; close with unsaved changes asks, each of the three answers; Save with a duplicate account stays open on that account; resize down to the minimum and up, in English and German; the frame is remembered after a restart; a typed token is gone after Cancel.

- [ ] **Step 4: Update `README.md`, `docs/TROUBLESHOOTING.md` and `AGENTS.md`** where they say "Settings > …" in a way that no longer matches the pane names, or say Settings is in the popover.

- [ ] **Step 5: Run `scripts/check.sh`.** Expected: `All checks passed.`

- [ ] **Step 6: Commit.** `docs: record the settings window (ADR 0023)`
