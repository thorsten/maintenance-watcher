# Changelog

Generated from the commit history by `scripts/changelog.sh`. Do not edit by hand.

## v0.8.3 (2026-12-05)

### Features

- **site:** show the privacy promises as a panel with checks (177882f)
- **site:** add a hero, brand colours and feature icons to the page (e2ce460)

### Fixes

- distrust fork branches, return refresh findings, lose no accounts (22957a8)

## v0.8.2 (2026-12-02)

### Features

- **app:** show the display name of an Azure DevOps account (f562d3f)
- **app:** show the budget reset for every platform that reports one (2889a20)

### Fixes

- **azure-devops:** count a full page by the entries the service sent (d45f0bb)
- **core:** refuse a link with a port on the plain host rule (a4ff629)

## v0.8.0 (2026-12-02)

### Features

- **app:** show the reset time in the Azure DevOps budget line (2654f57)
- **app:** preview Azure DevOps organisation refusal and token hint (78c6d69)
- **app:** explain an Azure DevOps account in Diagnostics (e375606)
- **app:** add the Azure DevOps account form and texts (2d5d982)
- **app:** use an Azure DevOps account (82a83cd)
- **core:** read Azure DevOps pull requests (d5ba83b)
- **core:** map Azure DevOps pull requests to snapshots (9196999)
- **core:** add the Azure DevOps target with a read-only REST client (758f7bf)

### Fixes

- **azure-devops:** end the refresh on transient failures (b939b06)
- **core:** refuse dot segments and ports in a tenant link rule (349af1b)
- **core:** end a refresh on a rejected token and use the detail (d6bc6b3)

## v0.7.1 (2026-12-01)

### Fixes

- **app:** decide a refused quit before AppKit is told to wait (b06b720)
- **app:** refresh after a token stored with the Save Token button (6c6f0c4)
- **app:** say in Settings why a control is off (16af3cd)
- **app:** refuse a quit while another settings sheet is open (df7c990)
- **app:** ask before quitting with unsaved settings, refresh after token (b6fddf3)
- **app:** keep a refresh pass alive and run a refresh asked during it (a7288b1)

## v0.7.0 (2026-12-01)

### Features

- **app:** open Settings in its own window (a8c2d32)
- **app:** add the settings views for a window (81b593b)
- **gitlab:** count the projects whose merge requests were read (1b29171)
- **app:** explain a GitLab account in Diagnostics (e91291b)
- **app:** add and edit GitLab accounts in Settings (08fa49a)
- **app:** use GitLab accounts with a token from the keychain (308f689)
- **gitlab:** read update merge requests of member projects (dd9f014)
- **gitlab:** add queries, response types and mapping (b0215d5)
- **gitlab:** add the adapter target and its GraphQL client (422e221)
- **app:** run the diagnostics for every account (9022bf6)
- **app:** add and remove accounts in Settings (e892426)
- **app:** show which account failed and tell equal repositories apart (5ad6c5b)
- **app:** refresh and show several accounts (bb12cb7)
- **app:** cache the list of each account (d83b544)
- **app:** keep credentials per account (bfc6d62)
- **app:** keep a list of accounts in the settings (3a39c18)
- **core:** schedule the refresh over several accounts (8382178)
- **core:** merge the lists of several accounts (786d58d)
- **core:** refresh several accounts in one pass (265520e)

### Fixes

- **app:** let only the key Settings window take Escape and Command-W (859e714)
- **app:** pin the settings sidebar and heighten the list editors (1ca44bc)
- **app:** drop the diagnostics report when the names switch changes (7c14265)
- **app:** ask before removing a stored token (fc7c6fb)
- **app:** say when to enter the token again after a host change (cae0abd)
- **app:** store a typed token when Settings is saved (8c426db)
- **app:** send Escape in Settings through the close question (af0ef05)
- **app:** make empty settings fields visible (b59ae8b)
- **app:** show an account refusal under the field it is about (235c4e4)
- **app:** keep the old keychain entry until the new one is stored (ffadd96)
- **app:** keep the platform in lower case and word the form for GitLab (89a6334)
- **app:** word GitLab errors and diagnostics for a token account (d85061f)
- **gitlab:** send GitLab requests without cookies (87ad209)
- **app:** leave GitHub-only lines out of a GitLab account's diagnostics (fa912d8)
- **gitlab:** pseudonymise fixtures and require iids for notes (5d13d32)
- **gitlab:** test redirects end to end and bound rate-limit waits (268554b)
- **app:** read the old keychain entry for GitHub only (78524a9)
- **app:** open a link only on the pull request's own host (59b2db4)
- **app:** store account hosts in lower case (c09ed35)
- **app:** keep a typed token with the account it was typed for (710e913)
- **app:** drop an account's list on identity change, also in cache (c928340)
- **app:** retire the old keychain entry when a token is saved (4b0b6d0)
- **test:** build the request stub on Linux (f36f915)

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
