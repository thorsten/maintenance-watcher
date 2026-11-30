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

## Runs

| Date | Commit | macOS | By | Result |
| --- | --- | --- | --- | --- |
| 2026-11-30 | `700e8b5` (v0.0.1) | 27.2.1 | Thorsten Rinne | Pass |
