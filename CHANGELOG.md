# Changelog

Generated from the commit history by `scripts/changelog.sh`. Do not edit by hand.

## v0.6.0 (2026-12-01)

### Features

- **core:** add a mock list with every agent result (fc79722)
- **app:** show the agent's status and the pull requests it replaces (45296f4)
- **github:** read the comments of agent pull requests (b8bde65)
- **core:** fold pull requests that an agent pull request replaces (b3e2bb7)
- **core:** read the agent's status comment (a6821ad)
- **site:** add a light and dark switch and a GitHub link to the header (810e03a)

### Fixes

- **core:** take the attention state from the rows of the list (4958841)
- **app:** expand agent rows that update a single package (a2a294c)
- **github:** read agent comments safely and within one request limit (e6f2db6)
- **core:** fold only under a ready agent pull request (18627cb)
- **core:** bound the agent's cost and keep its summary on one line (84aefda)

## v0.5.3 (2026-11-30)

### Features

- **app:** widen the popover and let its height follow the screen (e20e984)

### Fixes

- **ci:** let the Pages deployment survive a re-run and a slow listing (964682c)

## v0.5.2 (2026-11-30)

### Features

- **site:** show the current version and copy the Homebrew command (852b433)

### Fixes

- **ci:** publish the update feed through the Pages workflow on main (705aa18)

## v0.5.0 (2026-11-30)

### Features

- **site:** keep English only and add the legal notice (f559a26)
- **site:** add the project site in English and German (880d9e5)
- **app:** add signed updates with Sparkle (5431ba9)

## v0.4.0 (2026-11-30)

### Features

- **app:** add settings, filter bar and ignore actions to the popover (d5b55ea)
- **app:** add diagnostics report (9f9d35a)
- **app:** add notifications with a stored ledger and launch at login (1a26d66)
- **app:** add English and German texts (d3d145e)
- **app:** add a rotating log file of fixed events (6de7a03)
- **app:** keep an own token in the keychain (2ba3d9c)
- **app:** add settings.json with schema version and migration (36f7642)
- **core:** add list filter, owner discovery and refresh diagnostics (8b8968a)

### Fixes

- **app:** keep no HTTP cache on disk and report the right version (10efa18)

## v0.3.0 (2026-11-30)

### Features

- **app:** add the app icon and the menu bar glyph (ff2acec)
- **app:** add status item, list actions and scheduled refresh (7c7022f)
- **app:** keep the last list in a cache file (7c5c8d3)
- **core:** report when the list needs attention (f384084)
- **core:** allow only https links on the configured host (0002cfd)
- **core:** add refresh policy with rate limit stretching (2f675be)

### Performance

- **github:** refresh in two steps, a light search then details by id (85f9cf5)

## v0.2.0 (2026-11-30)

### Features

- **app:** read the token from the GitHub CLI and go live (fee3f22)
- **github:** read update pull requests with GraphQL queries (2f217ee)
- **core:** extend scope and add rate limit reporting (15d770e)
- **core:** leave out Renovate onboarding pull requests (060099b)

### Fixes

- **core:** pair Dependabot's Maven package with its version change (9f74760)

## v0.1.0 (2026-11-30)

### Features

- **core:** add change detection for notifications (f5970c7)
- **core:** add ignore list and overview with counter (7980ccf)
- **core:** sort the list by F4 and order groups by urgency (64de586)
- **core:** classify pull requests and parse package updates (95a896b)
- **core:** add update type calculation from versions (508ba32)

## v0.0.1 (2026-11-30)

### Features

- **app:** add menu bar app with counter and popover from mock data (a49f0b7)
- **github:** add adapter target as placeholder (86d9b31)
- **core:** add mock adapter with a varied fixed list (8d37e37)
- **core:** add review counter and grouping by repository (492e990)
- **core:** add domain model and adapter contract (75ae5f2)
