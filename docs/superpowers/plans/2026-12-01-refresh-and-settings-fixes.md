# Refresh and Settings Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the behaviour faults that the reviews of multi-account, the GitLab adapter and the settings window left open, for a 0.7.1 release.

**Architecture:** The list model owns its refresh pass as a task of its own, so that a caller that is cancelled (the scheduler on wake) no longer cancels the pass, and a refresh asked for during a pass is run once after it. The settings draft learns two things at save time (a stored token refreshes, a failure flag is cleared on discard) and the app asks before it quits with unsaved settings. The settings panes say why a control is off.

**Tech Stack:** Swift 6, SwiftUI/AppKit, Swift Testing, package `MaintenanceCore`.

**Spec:** There is no separate design document. This plan is the specification; the behaviour it changes is described in `docs/adr/0021-multi-account.md` and `docs/adr/0023-settings-window.md`. Read `AGENTS.md` first: it is binding.

## Global Constraints

- `scripts/check.sh` must end with `All checks passed.` before every commit.
- `MaintenanceCore` is Foundation-only and must pass `swift test` on Linux.
- No test touches the real keychain, login items, notification centre, settings file or `gh`. No test touches the network.
- Tokens never reach logs, error messages, settings files or the UI.
- Views contain no logic. Every text the app shows has a key in `L10n` and a wording in English and German. Every UI state has a SwiftUI preview backed by the mock adapter.
- Conventional Commits, subject at most 72 characters, no `Co-Authored-By` trailer. Never push. Never edit `CHANGELOG.md`.
- Run `xcodegen generate` after adding or removing a file.
- Test-first: see each new test fail before writing the code.
- Never use `pkill` or `killall` on "Maintenance Watcher": the owner's installed app runs on this machine.

## Review Focus

- A pass is running and three refreshes are asked for: exactly one more pass follows, not three.
- The Mac wakes while a pass is in flight: no account ends as failed because of the restart, and a rate-limit wait survives.
- The accounts change during a pass and a refresh is asked for: the follow-up pass asks the new accounts.
- Quit is chosen while the unsaved-changes sheet is already open: no second sheet, and the app does not hang in "terminating later".
- Save stores a token but the keychain refuses: the window stays open and the app still refreshes only when the applied draft needs it.

---

### Task 1: A refresh pass that survives its caller and is not lost

**Files:**
- Modify: `Packages/MaintenanceCore/Sources/MaintenanceCore/Logic/AccountRefresh.swift`
- Modify: `App/Sources/PullRequestListModel.swift`
- Modify: `App/Sources/RefreshScheduler.swift` (comment only, if its behaviour description changes)
- Test: `Packages/MaintenanceCore/Tests/MaintenanceCoreTests/` (the existing file that tests `AccountRefresh`), `AppTests/` (the existing file that tests `PullRequestListModel.refresh`)
- Modify: `docs/adr/0021-multi-account.md` (one paragraph under its consequences)

**Interfaces:**
- Produces: `PullRequestListModel.refresh() async` keeps its signature. New behaviour: it returns when no pass is running any more.

**Behaviour to build:**

1. `AccountRefresh.refresh(_:from:now:)`: when the surrounding task is cancelled after the attempt (`Task.isCancelled`), it returns `before` unchanged: no error, no new time, no rate-limit query. A cancelled pass therefore leaves every account as it was, including `.rateLimited(resetAt:)`.
2. `PullRequestListModel.refresh()`:
   - No pass running: start one in an unstructured `Task` that the model holds (`private var pass: Task<Void, Never>?`), and await it. Cancelling the caller does not cancel the pass.
   - A pass running: set `private var followUp = true` and await the running task. Nothing else.
   - The held task runs the present body of `refresh()` as one pass, and repeats it while `followUp` was set during the pass (clear the flag at the start of each pass). It clears `pass` as its last statement.
   - `isRefreshing` stays true from the start of the first pass to the end of the last one.

- [ ] **Step 1: Core test, cancelled pass.** In the `AccountRefresh` tests add `cancelledPassKeepsEveryState`: two accounts whose adapter suspends until the test cancels the task that called `AccountRefresh.run`; `previous` holds for the first a list with `fetchedAt`, for the second `error: .rateLimited(resetAt: nil)`. Expect `result == previous`. Use the suspending test adapter the test target already has; add one only if there is none.
- [ ] **Step 2: Run it, see it fail** (`cd Packages/MaintenanceCore && swift test --filter cancelledPassKeepsEveryState`).
- [ ] **Step 3: Implement point 1.** Run the test, see it pass.
- [ ] **Step 4: Model tests.** Add to the model's refresh tests:
  - `refreshAskedDuringAPassRunsOnceMore`: an adapter that counts calls and suspends on the first; start `refresh()`, call `refresh()` three more times while the first is suspended, release. Expect exactly 2 calls of `listUpdatePullRequests`, and `isRefreshing == false` after all four calls returned.
  - `followUpPassAsksTheNewAccounts`: during the suspended first pass call `reconfigure(accounts:)` with a second account, then `refresh()`. After release expect a state for the second account.
  - `cancelledCallerDoesNotFailTheAccounts`: start `refresh()` inside a `Task`, cancel that task while the adapter is suspended, release. Expect `failures.isEmpty` and the list of the adapter shown.
- [ ] **Step 5: Run them, see them fail.**
- [ ] **Step 6: Implement point 2.** Run the model tests and the whole suite.
- [ ] **Step 7: ADR.** In `docs/adr/0021-multi-account.md` add to the consequences: a pass belongs to the model and is not cancelled with its caller; a refresh asked for during a pass runs once after it; a cancelled pass changes no account.
- [ ] **Step 8:** `scripts/check.sh`, the Linux check from `AGENTS.md` if Docker is available (say so in the report if not), then commit: `fix(app): keep a refresh pass alive and run a refresh asked during it`.

### Task 2: Save, discard and quit handle the draft completely

**Files:**
- Modify: `App/Sources/AppController+Settings.swift`, `App/Sources/AppController.swift`
- Modify: `App/Sources/SettingsWindowController.swift`, `App/Sources/MaintenanceWatcherApp.swift` (`AppDelegate`)
- Test: `AppTests/AppControllerTests+Settings.swift`, `AppTests/SettingsWindowTests.swift`
- Modify: `docs/adr/0023-settings-window.md`, `docs/MANUAL-CHECKLIST.md`

**Behaviour to build:**

1. `saveSettings()` returns `needsRefresh == true` also when it stored a typed token (the account can be read now). When the keychain refused the token, `needsRefresh` is what `apply(draft)` returned, as today.
2. `discardSettings()` and `beginSettings()` (when it creates a new draft) clear `tokenSaveFailed`.
3. Quitting with unsaved settings asks. `AppDelegate.applicationShouldTerminate(_:)`:
   - `controller.settingsCloseBehaviour == .close`: `.terminateNow`.
   - `.ask`: bring the Settings window to the front, show the existing Save/Discard/Cancel sheet, return `.terminateLater`; answer with `NSApp.reply(toApplicationShouldTerminate:)`: true after Discard and after a Save that saved, false after Cancel and after a refused Save.
   - A sheet already on the window: answer the question when that sheet ends; never a second sheet.
   - Add to `SettingsWindowController`: `func confirmBeforeQuitting(_ reply: @escaping @MainActor (Bool) -> Void)`. The sheet code is shared with `askBeforeClosing`. The decision "which answer leads to which reply" is a pure function that the tests cover: `static func quitReply(for answer: UnsavedAnswer, saved: Bool) -> Bool` with `enum UnsavedAnswer { case save, discard, cancel }`.
   - Both quit paths (`StatusItemController`, `PopoverView`) already call `terminate`; they need no change.

- [ ] **Step 1: Tests.** In `AppControllerTests+Settings.swift`:
  - `savingATypedTokenAsksForARefresh`: draft unchanged except a typed token, token store accepts; expect `saveSettings() == (saved: true, needsRefresh: true)`.
  - `refusedTokenKeepsTheRefreshDecisionOfTheDraft`: token store refuses, draft otherwise unchanged; expect `(saved: false, needsRefresh: false)`.
  - `discardClearsTheTokenFailure`: after a refused token, `discardSettings()`; expect `tokenSaveFailed == false`. The same after `discardSettings()` then `beginSettings()`.
  In `SettingsWindowTests.swift`: `quitReply` table: (save, saved: true) true; (save, saved: false) false; (discard, either) true; (cancel, either) false.
- [ ] **Step 2: Run them, see them fail.**
- [ ] **Step 3: Implement points 1 to 3.** Run the tests.
- [ ] **Step 4: Documents.** ADR 0023: a stored token refreshes; quitting asks like closing. `docs/MANUAL-CHECKLIST.md`, settings window section: "Change a setting, choose Quit: the question appears; Cancel keeps the app running; Discard quits." and "Type a token for an account without one, Save: the list of that account appears without a manual refresh."
- [ ] **Step 5:** `scripts/check.sh`, commit: `fix(app): ask before quitting with unsaved settings and refresh after a token`.

### Task 3: The settings panes say why a control is off

**Files:**
- Modify: `App/Sources/Views/Settings/AccountDetail.swift`, `AccountsPane.swift`, `DiagnosticsPane.swift`
- Modify: `App/Sources/AppController+Settings.swift` (reasons as properties; no logic in views)
- Modify: `App/Sources/Localization/L10n.swift`, `App/Resources/en.lproj/Localizable.strings`, `App/Resources/de.lproj/Localizable.strings`
- Modify: `App/Sources/Previews/PreviewSupport.swift` or the panes' preview blocks
- Test: `AppTests/AppControllerTests+Settings.swift`, the test that pins the German texts

**Behaviour to build:**

1. Reasons, as controller properties returning an `L10n` key or nil, shown as a secondary caption directly under the control with `Text(verbatim:)`:
   - "Test Connection" off because `connectionEdited(account)`: key `account.test.needsSave`. English: "Save the settings to test the changed connection." German: "Sichere die Einstellungen, um die geänderte Verbindung zu testen."
   - "Run Diagnostics" off because the names switch differs from the saved one: key `diag.needsSave`. English: "Save the settings to run the diagnostics with this choice." German: "Sichere die Einstellungen, um die Diagnose mit dieser Auswahl auszuführen."
   - Remove-account button off because one account is left: no caption; `.help` with key `account.remove.lastOne`. English: "The last account cannot be removed." German: "Das letzte Konto kann nicht entfernt werden."
   - No caption while the control is off only because its own action is running.
   - Properties: `var connectionTestHint: L10n.Key?` (for the edited account), `var diagnosticsHint: L10n.Key?`, `var removeAccountHint: L10n.Key?`. Use the key type the project has; keep the names.
2. One caption under the token buttons, key `account.token.immediate`. English: "Save Token and Remove Token take effect at once, without Save." German: "„Token sichern“ und „Token entfernen“ wirken sofort, ohne Sichern."
3. German wording, one verb for the owner's action: "sichern". Change `account.token.save` to "Token sichern" and `error.auth.token` to "Kein gültiger Token. Sichere einen Token unter Einstellungen > Konten und aktualisiere dann." Texts that describe a state ("im Schlüsselbund gespeichert", "werden nicht gespeichert") stay.
4. The group title `settings.group.hidden` becomes "Ignored" / "Ignoriert", to match the fields under it.

- [ ] **Step 1: Tests.** `connectionTestHint` is the key for an edited host and nil for an unedited account; `diagnosticsHint` is the key when the draft's names switch differs and nil otherwise, also nil while diagnostics run with an equal switch; `removeAccountHint` is the key with one account and nil with two. Update the tests that pin the changed German texts.
- [ ] **Step 2: Run them, see them fail.**
- [ ] **Step 3: Implement.** Add a preview for each new caption state (edited connection, changed names switch), in English, backed by the mock adapter.
- [ ] **Step 4:** `scripts/check.sh`, commit: `fix(app): say in Settings why a control is off`.
