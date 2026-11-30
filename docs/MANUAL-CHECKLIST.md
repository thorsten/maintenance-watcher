# Manual checklist: menu bar item and popover

The menu bar item and the popover are checked by a person on a Mac. Automated tests cover the view model, not what appears on screen.

Record each run at the end of this file with date, commit and macOS version.

## Prepare

```sh
scripts/check.sh
open -n "build/DerivedData/Build/Products/Debug/Maintenance Watcher.app" --args --mock
```

## M0 checks (mock mode)

- [ ] No Dock icon appears and the app is not in the Cmd+Tab switcher.
- [ ] The menu bar shows a box glyph with the number `8` next to it.
- [ ] The glyph and the number are legible on a light and on a dark menu bar.
- [ ] A left click opens the popover below the item; a second click or a click elsewhere closes it.
- [ ] Header: "10 open updates, 8 to review", the time of the last refresh and a refresh button.
- [ ] Four groups in this order: `acme/storefront` (4), `acme/billing-api` (3), `acme/docs-site` (2), `acme/infra` (1).
- [ ] A group collapses and expands with a click on its disclosure triangle.
- [ ] Rows show package and version change, for example `symfony/console 7.3.1 → 7.3.2`; grouped updates show `3 packages` and `4 packages`; the unparsed one shows its title "Update dependencies".
- [ ] All badges appear somewhere: patch, minor, major, digest, unknown; Dependabot, Renovate, Agent, Other; security; draft.
- [ ] All four CI symbols appear (check, cross, clock, dash), each with a tooltip that names the state.
- [ ] The refresh button and Cmd+R refresh; the time in the header updates.
- [ ] The footer says "Mock data". "Quit" and Cmd+Q end the app and the menu bar item disappears.
- [ ] The popover looks right in light and in dark appearance.

## M0 checks (live mode, no arguments)

- [ ] The menu bar shows the glyph without a number.
- [ ] The popover shows one error line saying the GitHub adapter is not implemented yet, and "No data yet."
- [ ] No network request is made (the adapter is a placeholder until M2).

## Runs

| Date | Commit | macOS | By | Result |
| --- | --- | --- | --- | --- |
| 2026-11-30 | `700e8b5` (v0.0.1) | 27.2.1 | Thorsten Rinne | Pass |
