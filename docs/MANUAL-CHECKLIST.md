# Manual checklist: menu bar item and popover

The menu bar item and the popover are checked by a person on a Mac. Automated tests cover the view model, not what appears on screen.

Record each run at the end of this file with date, commit and macOS version.

## Prepare

```sh
scripts/check.sh
open -n "build/DerivedData/Build/Products/Debug/Maintenance Watcher.app" --args --mock
```

## Menu bar item (mock mode)

- [ ] No Dock icon appears and the app is not in the Cmd+Tab switcher.
- [ ] In Finder the app shows the blue icon with the white package and the green arrow.
- [ ] The menu bar shows the package glyph with a dot at its top right (attention state) and the number `8` next to it.
- [ ] The glyph and the number are legible on a light and on a dark menu bar.
- [ ] Hovering shows the tooltip "Maintenance Watcher, 8 to review, needs attention".
- [ ] A left click opens the popover below the item; a second click, a click elsewhere or Esc closes it.
- [ ] A right click (and a control-click) opens a menu with "Refresh" and "Quit Maintenance Watcher" and does not open the popover.
- [ ] "Refresh" in that menu refreshes; the glyph shows three dots above the package for a moment.
- [ ] "Quit Maintenance Watcher" ends the app and the menu bar item disappears.

## Popover (mock mode)

- [ ] Header: "10 open updates, 8 to review", "Last refresh just now" and a refresh button.
- [ ] Four groups in this order: `acme/storefront` (4), `acme/billing-api` (3), `acme/docs-site` (2), `acme/infra` (1).
- [ ] In `acme/storefront` the order is: guzzle (security), "3 packages" (Agent), symfony/console, phpunit (CI failed).
- [ ] A click on a group header collapses and expands the group.
- [ ] Rows show package and version change, for example `symfony/console 7.3.1 → 7.3.2`; the unparsed one shows its title "Update dependencies".
- [ ] "3 packages" and "4 packages" have a chevron button; it shows and hides the package list without opening the browser.
- [ ] Expanded, the agent row "3 packages" also shows the agent's summary ("Merged three updates and fixed one test."), "Run: 7 min" and "Cost as reported by the agent: $0.42".
- [ ] All badges appear somewhere: patch, minor, major, digest, unknown; Dependabot, Renovate, Agent, Other; security; draft.
- [ ] All four CI symbols appear (check, cross, clock, dash), each with a tooltip that names the state.
- [ ] A click on a row opens `https://github.com/acme/…/pull/…` in the default browser (the page does not exist; the address is what counts).
- [ ] A right click on a row offers "Open in Browser" and "Copy Link"; the copied text is the pull request's address.
- [ ] Arrow down and up move a highlight through the rows and skip collapsed groups; the list scrolls with it.
- [ ] Enter opens the highlighted row in the browser.
- [ ] Cmd+R and the refresh button refresh.
- [ ] The footer says "Mock data".
- [ ] The popover looks right in light and in dark appearance.

## Live mode (no arguments)

Needs `gh auth login` once. The app only reads.

- [ ] On the very first start the popover says "Loading…" and the glyph shows three dots above the package; after about ten seconds the counter appears.
- [ ] The counter and the list match what GitHub shows for your open dependency-update pull requests.
- [ ] A click on a row opens the right pull request.
- [ ] Quit and start again: the list and the counter are there at once, with "Last refresh … ago", before the refresh finishes.
- [ ] Switch the network off and refresh: the list stays, the header says "List from … ago", one error line appears, and the glyph shows an exclamation mark instead of the arrow.
- [ ] Switch the network on and refresh: the error line disappears.
- [ ] Leave the app running for more than five minutes: "Last refresh" has updated by itself.
- [ ] Put the Mac to sleep and wake it: the app refreshes shortly after.
- [ ] With `gh auth logout` (or `gh` moved away) a refresh shows "Not signed in. Run `gh auth login` …" and keeps the list.

## Filter, settings and language (mock mode)

Mock mode keeps nothing: no settings file, keychain, cache or log is touched.

- [ ] The header has three buttons: filter, gear, refresh. Cmd+F shows the filter bar and puts the cursor into its text field.
- [ ] Typing `symfony` leaves two rows; the header says "2 of 10 shown". The menu bar counter stays `8`.
- [ ] The menus Type, CI and Origin each narrow the list and show how many values are on, for example "CI (2)". "Security only" leaves one row. Clear resets everything.
- [ ] A filter that matches nothing shows "No update matches the filter."
- [ ] A right click on a single-package row offers "Ignore Repository" and "Ignore Package …"; on a grouped row only "Ignore Repository". Choosing one removes the rows and lowers the counter.
- [ ] The gear and "Settings…" in the right-click menu each open the Settings window (not a panel in the popover), and the popover closes. The popover shows the list only.
- [ ] Command-comma is no global shortcut: it works only while the app is active. With the popover open and focused it is the gear's shortcut: the Settings window opens and the popover closes. With the Settings window in front and another pane selected, it keeps the window and its draft. With another app in front and the popover closed, it does nothing for this app.
- [ ] Open Settings from another app (for example Finder in front): the window comes to the front and has the focus.
- [ ] Open Settings, type something into the Agent pane's label, close nothing, and open Settings again by the gear: the same window comes to the front and the typed text is still there.
- [ ] Cancel discards a change without asking: change the label in the Agent pane, choose Cancel, open Settings again. The old label is back.
- [ ] Escape takes the way of the close button: with a change, it asks "Save the changes to the settings?" with Save, Discard and Cancel; without a change, it closes at once. It also works while the cursor is in a multi-line field (Accounts > Scope > Extra repositories). While the Add Account sheet or a confirmation is shown, Escape closes only that sheet.
- [ ] Close with unsaved changes (change something, then use the close button, and Command-W in a second run): a sheet asks "Save the changes to the settings?" with Save, Discard and Cancel. Save saves and closes. Discard closes and the change is gone. Cancel keeps the window open with the change still there. Command-W also works with Caps Lock on.
- [ ] Close without any change (close button, Command-W): no question.
- [ ] Change a setting, choose Quit: the question appears; Cancel keeps the app running; Discard quits.
- [ ] Change a setting, choose Quit, then Save in the question: the setting is saved and the app quits.
- [ ] Change an account so that Save refuses it (a duplicate account), choose Quit, then Save in the question: the app keeps running, the window stays open on the Accounts pane with the reason shown.
- [ ] Change a setting, choose Quit twice (for example the menu item, then Command-Q) while the question is open: one question only; its answer decides both.
- [ ] Open the Add Account sheet, change a setting, choose Quit: the app does not quit, does not hang, and the Add Account sheet stays as it was. Close the sheet, choose Quit again: the question appears.
- [ ] Change a setting, minimise the Settings window, choose Quit: the window comes back to the front with the question.
- [ ] Type a token for an account without one, Save: the list of that account appears without a manual refresh.
- [ ] Save with a duplicate account (same platform, host and login as another one, edited in the form): the window stays open on the Accounts pane, that account is selected, and the refusal shows under the field it is about. Fix it and Save works.
- [ ] Type a token into the Accounts pane without saving it, choose Cancel, and open Settings again: the token field is empty. The same after selecting another account.
- [ ] Paste a token into the Accounts pane and press Return: the token is stored ("A token is stored in the keychain."), and the window closes.
- [ ] Paste a token into the Accounts pane and press Escape: the question "Save the changes to the settings?" appears.
- [ ] With the Settings window open and a change in it, open the popover and press Escape there: only the popover closes; the Settings window stays and asks nothing.
- [ ] Type a second line into a list editor (Accounts > Scope > Extra repositories, or Refresh > Ignored): the line break stays while typing. Each list editor shows about eight lines, also in a large window.
- [ ] Try to drag the divider between the sidebar and the pane fully to the left: the sidebar stays.
- [ ] The selected row of the sidebar is readable in light and dark.
- [ ] Make the window as small as it goes (860 by 560) and as large as the screen, in English and in German: nothing is cut off, the Accounts form and the lists stay usable, the buttons Cancel and Save stay visible.
- [ ] Move and resize the window, quit the app and start it again: the window opens with the same frame.
- [ ] Settings window > General > Language: German, then Save. Every text in the popover, the right-click menu, the tooltip and the window and its title is German. Back to English works without a restart.
- [ ] Settings window > General > Appearance: Light and Dark change the popover and the window after Save; System follows macOS.
- [ ] Settings window > Refresh > Ignored: the entries ignored above are listed and can be removed; after Save the rows are back. With the window open, ignore a repository from the popover list: the entry shows in the list at once and is still there after Save.
- [ ] Settings window > Diagnostics > Run Diagnostics lists the checks with a symbol each; Copy as Text puts them on the clipboard.

## Settings that touch the system (live mode)

- [ ] After changing a setting, `~/Library/Application Support/info.rinne.maintenance-watcher/settings.json` exists, has `"schema_version" : 2` and contains no token.
- [ ] Add a key by hand to that file, change a setting in the Settings window and save, and check that the key is still there.
- [ ] Write `{` into the file and start the app: one line says the file cannot be read, the app works on defaults, and the file is unchanged after changing a setting.
- [ ] Settings window > Accounts: save a token. "A token is stored in the keychain." appears, the field is empty again, and Keychain Access shows an entry for the account. Remove Token first asks "Remove the stored token of <account>?"; Cancel keeps the token, Remove Token deletes it.
- [ ] With "Own token only" and no token stored, a refresh says "Not signed in …".
- [ ] Settings window > Accounts > Connection > Test Connection shows "Connected as <your login>".
- [ ] Settings window > Accounts > Scope > Load Owners lists your account and organisations. Switch one off, Save: its repositories are gone after the refresh.
- [ ] Settings window > Refresh > Schedule: set 1 min and watch "Last refresh" renew every minute.
- [ ] Notifications: with the app running, wait for a new security update or a CI failure on an update pull request (or change the agent label in Settings window > Agent to one that an open pull request carries). One notification appears, names repository and package, and a click opens the pull request. A restart does not repeat it.
- [ ] Settings window > General > Launch at login: switch it on. Either it stays on and the app is listed in System Settings > General > Login Items, or the switch goes back with a line explaining why.
- [ ] Run Diagnostics against your account: every line makes sense, and the copied text contains neither a token nor, without the opt-in, a name of an organisation or repository.
- [ ] `~/Library/Logs/info.rinne.maintenance-watcher/maintenance-watcher.log` has lines with times and counts, and no repository name, title or token.

## Several accounts (live mode)

Needs a second account: another login on github.com, or a GitHub Enterprise Server. Nothing in the automated tests runs against a real second account or the real keychain, so this section is the only check of both.

- [ ] Settings window > Accounts > Add account: enter the second account's host (and login) and save its token. Save. Both lists appear in one list, and the counter adds them up.
- [ ] Settings window > Diagnostics > Run Diagnostics shows "Account 1" and "Account 2", each with its own checks.
- [ ] Break the second account's token (save a wrong one). After a refresh its line appears in the popover with "list from … ago", its pull requests stay, the first account's list is fresh, and the glyph shows the error state.
- [ ] Fix the token. After the next refresh the line goes, and no notification appears.
- [ ] Add a second account on the same host with a login. Both work; Test Connection shows each login.
- [ ] Settings window > Accounts > Remove account. Its rows are gone from the list at once, and Keychain Access no longer shows its entry. With one account left, its remove button is disabled.
- [ ] Add an account, and check that its first list raises no notification.
- [ ] Start once with a version 1 `settings.json` (the old `account` key, schema 1) and an own token saved by the earlier version. The backup `settings.backup-v1.json` exists, the file now has `accounts` and schema 2, and the token still works without being entered again.

## GitLab (live mode)

Run by the owner on his instances, on Community Edition and on Enterprise Edition where he has both. Nothing was run against a real GitLab instance during the build, so this section is the acceptance of the GitLab adapter; the owner's first run is in the table "Runs". Use a token with the scope `read_api` only. Write no host name or token into a document.

- [ ] Create a personal access token with the scope `read_api` and nothing else.
- [ ] Settings window > Accounts > Add account, choose GitLab, enter the host name only. A host with a port or a path is refused with a text that says so. Save the token. The form shows no credential source and no `gh` path.
- [ ] Settings window > Accounts > Connection > Test Connection shows "Connected as <your user name>".
- [ ] After Save and a refresh, compare the list with the instance, merge request by merge request:
  - [ ] A Renovate merge request is listed with package, versions, update type and origin.
  - [ ] A draft is listed and not counted.
  - [ ] A merge request with a failed pipeline shows failing CI.
  - [ ] A merge request with a conflict shows the conflict.
  - [ ] A merge request you approved shows approved and is not counted.
  - [ ] On an Enterprise Edition instance with approval rules, a merge request that lacks required approvals shows review required, and one that has them shows none (unless you approved it).
  - [ ] On a Community Edition instance, note what the review state shows for a merge request without any approval (expected: review required) and for one a colleague approved (expected: none). Note the same two on an Enterprise Edition instance with approval rules.
  - [ ] A project reached through a group is listed.
  - [ ] A project reached directly, as a project member, is listed.
  - [ ] A project in a subgroup is listed under its full path (`group/subgroup/project`).
- [ ] The counter equals the open, non-draft update merge requests you have not approved, plus those of the other accounts.
- [ ] A click on a row opens the merge request in the browser, on the account's host.
- [ ] Ignore a three-part project (right click > Ignore Repository). Its rows go and the counter falls. Settings window > Refresh > Ignored lists it with its full path; removing it brings the rows back.
- [ ] Settings window > Accounts > Scope > Load Owners lists your user name and the top-level groups. Switch one off, Save: its projects are gone after the refresh. An extra repository of that group (full path) is still listed.
- [ ] Run Diagnostics: no GitHub CLI row; the token line says the token comes from the keychain; the security line, the budget line and the permission line use GitLab wording; the counts of projects, merge requests and requests make sense. The copied text contains no token and, without the opt-in, no host, group or project name.
- [ ] Remove the account. Its rows go at once, and Keychain Access no longer shows its entry.
- [ ] Add it again with a wrong token. After a refresh the popover shows the account's error line, and Diagnostics says the token was rejected. No token appears in the log.
- [ ] Switch the network off and refresh. The account's line says the host cannot be reached, its last list stays, and no notification appears. Switch the network on again; the line goes.
- [ ] If an instance has a certificate the Mac does not trust, the error is a network error and the app does not offer to skip the check.

## Azure DevOps (live mode)

Run by the owner on his organisations, with the first release that contains the adapter (he can test only a released app; ADR 0024). Nothing was run against a real Azure DevOps during the build. The adapter was built from Microsoft's REST reference, version 7.1, so this section is the acceptance of the Azure DevOps adapter; the owner's first run is in the table "Runs". Use a token for one organisation with the scope "Code (Read)" only. Write no organisation name or token into a document; use `contoso` as the example.

- [ ] Run the owner checks script and record the five answers (a to e) in [AZURE-DEVOPS-REQUESTS.md](AZURE-DEVOPS-REQUESTS.md), without organisation, project, user names or ids. In your own terminal, not in an agent session: `source scripts/azure-devops-owner-checks.sh`. It needs `curl` and `jq`, reads the token silently, and sends GET requests only. Then compare each answer with the assumption it tests (ADR 0024):
  - [ ] (a) `_apis/connectionData` answers for a token with "Code (Read)" only, with `api-version=7.1-preview.1`, and `authenticatedUser` holds the user's id. If not, stop: without the id nothing is ever "approved". The owner decides the fallback.
  - [ ] (b) The pull request list carries `labels`. If not, a pull request that is an update by its label alone is not found; Troubleshooting says so.
  - [ ] (c) The policy evaluations answer with "Code (Read)". Note the type id and name of a build validation, of a status check if one exists (then `PolicyTypes.status` gets its id), and of the reviewer policies.
  - [ ] (d) The repository list carries `isFork`, `isDisabled` and `webUrl` on each entry.
  - [ ] (e) The single pull request carries `labels` and a description longer than the list's 400 characters.
- [ ] Create a personal access token for one organisation with the scope "Code (Read)" and nothing else. A token for all organisations is not needed.
- [ ] Settings window > Accounts > Add account, choose Azure DevOps. The form asks for the organisation and shows no host field, no credential source and no `gh` path. Enter an address (`https://dev.azure.com/contoso` or `contoso.visualstudio.com`): it is refused with a text that says to enter the name only. Enter the name and save the token.
- [ ] Add a second account for a second organisation, in another tenant if you have one. Both work side by side, and Test Connection shows each.
- [ ] Settings window > Accounts > Connection > Test Connection shows "Connected as" with the user's display name (the id only when Azure DevOps sends no name).
- [ ] Test Connection with a wrong token must show a rejection. Unverified: the identity request might answer 200 with an anonymous identity for a wrong token; if it does, report it.
- [ ] After Save and a refresh, compare the list with each organisation, pull request by pull request:
  - [ ] A Renovate pull request is listed with package, versions, update type and origin.
  - [ ] A draft is listed and not counted.
  - [ ] A pull request with a failed build validation shows failing CI.
  - [ ] A pull request with a running build validation shows pending CI.
  - [ ] A pull request with a passed build validation shows passing CI.
  - [ ] A pull request with a conflict shows the conflict.
  - [ ] A pull request you approved shows approved and is not counted.
  - [ ] A pull request that lacks required reviewers or the minimum approval count shows review required.
  - [ ] A pull request whose only gate is a status check: note what CI shows (expected: none, see assumption 3 of ADR 0024).
  - [ ] A project with a space in its name is listed, its repositories with a space too, and their links open the right pages.
  - [ ] The full description of a pull request is parsed (a package table after the first 400 characters is read).
  - [ ] A pull request that has the label `security` (or `[security]` in a Renovate title) is marked as a security update.
- [ ] The counter equals the open, non-draft update pull requests you have not approved, plus those of the other accounts.
- [ ] A click on a row opens the pull request in the browser, on `dev.azure.com`, in the account's organisation.
- [ ] Ignore a repository (right click > Ignore Repository). Its rows go and the counter falls. Settings window > Refresh > Ignored lists it as `organisation/project/repository`; removing it brings the rows back. Type an entry of three parts by hand and check that it works too.
- [ ] Settings window > Accounts > Scope > Load Owners lists the projects. Switch one off, Save: its pull requests are gone after the refresh. An extra repository of that project (`project/repository`, with a space if a name has one) is still listed.
- [ ] If your Renovate or agent writes a status comment under the pull request creator's identity, its status shows; a comment by another account changes nothing.
- [ ] Run Diagnostics: no GitHub CLI row; the token line says the token comes from the keychain; the security line, the budget line and the permission line make sense for Azure DevOps; the counts of projects, pull requests and requests make sense (about two requests for each update pull request). The copied text contains no token and, without the opt-in, no organisation, project or repository name.
- [ ] Change the organisation of an account to another one and Save. The list drops, and the stored token stays; if it is not valid for the new organisation, the account shows an authentication error until a new token is saved.
- [ ] Remove an account. Its rows go at once, and Keychain Access no longer shows its entry.
- [ ] Add an account again with a wrong token against a real organisation. After a refresh the popover shows the account's error line, and Diagnostics says the token was rejected. No token appears in the log.
- [ ] Switch the network off and refresh. The account's line says the host cannot be reached, its last list stays, and no notification appears. Switch the network on again; the line goes.

## Agent status (only with an agent that writes status comments)

The mock list has no replaced pull requests; these items need real data that follows [AGENT-CONVENTION.md](AGENT-CONVENTION.md), level 2.

- [ ] An agent pull request whose status comment says `needs-attention` or `failed` shows the warning badge, and the menu bar glyph shows its attention state.
- [ ] A bot pull request named in `supersedes` of a `ready` agent pull request that is still open is not a row of its own; it appears under the expanded agent row, opens in the browser from there, and the counter does not include it.
- [ ] A status comment written by another account than the pull request's author changes nothing. Neither does one on a pull request from a fork.
- [ ] With `needs-attention` or `failed`, the pull requests named in `supersedes` stay rows of their own and count.
- [ ] Run Diagnostics: "Agent status" says how many agent pull requests carry a status comment.

## Updates and release (only with a signed release)

- [ ] In a build without a public key, "Check for Updates…" in the right-click menu is greyed out and Settings window > General says updates are not set up.
- [ ] In a released build, "Check for Updates…" opens Sparkle's window and reports either "up to date" or the new version with its release notes.
- [ ] With an older released version installed, the update downloads, installs and restarts the app, and the new version number shows in the log's "started" line.
- [ ] Settings window > General > "Check for updates automatically" can be switched off and stays off after a restart.
- [ ] The downloaded disk image opens without a Gatekeeper warning (`spctl --assess --type open --context context:primary-signature -v <dmg>` says "accepted").
- [ ] `brew install --cask thorsten/tap/maintenance-watcher` installs the same version.
- [ ] The project site shows the page and the legal notice, the download button leads to the latest release, and `appcast.xml` names the released version.

## Runs

| Date | Commit | macOS | By | Result |
| --- | --- | --- | --- | --- |
| 2026-11-30 | `700e8b5` (v0.0.1) | 27.2.1 | Thorsten Rinne | Pass |
| 2026-12-01 | `fddc343` (v0.7.0) | 27.2.1 | Thorsten Rinne | Pass |
| 2026-12-01 | `8f8e2bf` (before v0.7.1) | 27.2.1 | Thorsten Rinne | Pass |
| 2026-12-02 | `2654f57` | 27.2.1 | Thorsten Rinne | Pass, section "GitLab (live mode)" on an Enterprise Edition instance; the Community Edition item was not run |
| 2026-12-02 | `156bb1a` (v0.8.0) | 27.2.1 | Thorsten Rinne | Pass, section "Azure DevOps (live mode)"; the output of the owner checks script was not recorded |
| 2026-12-02 | `196ceed` (v0.8.2) | 27.2.1 | Thorsten Rinne | Pass, section "Updates and release": the installed 0.8.1 updated itself to 0.8.2 through the app. The other items of the section were not reported |
