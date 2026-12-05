# Maintenance Watcher — Specification

Nov 30, 2026 · @Thorsten Rinne

## Overview

Maintenance Watcher is a read-only menu bar app that shows every open dependency-update pull request across the owner's repositories and how many of them wait for review. It is a new, standalone repository. It works without the maintenance agent and gains extra information once the agent runs.

**Name:** Maintenance Watcher (repository `maintenance-watcher`), in line with Sandbox Watcher and as the counterpart to the maintenance agent. "The cockpit" remains the descriptive term in this document.

### Goals

- One number in the menu bar: update pull requests that need the owner's review.
- One list: all open update pull requests, grouped by repository, with update type, CI status, age and origin.
- A notification when a security update arrives or CI turns red on an update pull request.
- Every action is a link to the hosting platform. Review and merge happen there.

### Non-goals

- No approving, merging, closing, commenting or rebasing from the app. The app never writes to a hosting platform.
- No triggering of agent runs in v1.
- No GitLab or Azure DevOps in v1. The architecture must allow both later. GitLab came with M7, delivery 2 (ADR 0022); Azure DevOps with delivery 3 (ADR 0024). Not supported: Azure DevOps Server (self-hosted).
- No team features, no server component, no telemetry.
- No general pull request inbox. Only dependency updates are shown.

## Scenarios

The app serves one person who maintains many repositories, some of them open source, and reviews update pull requests in batches.

1. **Morning glance.** The menu bar shows `7`. The owner clicks, sees three repositories with pending updates, and opens the two green patch updates in the browser.
2. **Security update.** A Dependabot security pull request appears. The app sends one notification that names the repository and the package. A click opens the pull request.
3. **Broken update.** CI fails on an update pull request that was green. The app marks it red and notifies once.
4. **Agent hand-over.** The maintenance agent has prepared a pull request. The list shows it as "prepared by agent" and sorts it above raw bot pull requests.
5. **Nothing to do.** No open update pull requests. The icon shows no number and the popover says so in one line.
6. **Two accounts.** The owner has a private and a work account, or github.com and a GitHub Enterprise Server. One list and one counter cover both. When the work account fails, its line says so and its last list stays.

## Functional requirements (v1)

IDs are stable and are referenced by the acceptance criteria.

| ID | Requirement |
| --- | --- |
| F1 | Discover repositories, for every configured account: all repositories the authenticated account owns and those of every organisation it is a member of, plus single repositories added in Settings. Owners can be switched off individually. Archived repositories and forks are excluded by default. The accounts refresh at the same time and give one list and one counter (ADR 0021). |
| F2 | Fetch all open pull requests of those repositories and keep only dependency updates (see classification rules). |
| F3 | Show per pull request: repository, title, package name, from and to version, update type, CI status, review state, age, origin, security flag, draft flag. |
| F4 | Group the list by repository. Within a group sort by: security first, then agent-prepared, then CI green, then age (oldest first). |
| F5 | Menu bar counter = pull requests that are open, not draft, and not yet approved by the owner, regardless of CI status. Hidden when zero. |
| F6 | Filters: update type, CI status, origin, security only. A text filter matches repository and package. Filters persist. |
| F7 | Click on a row opens the pull request in the default browser. A secondary action copies the URL. |
| F8 | Refresh on a configurable interval (default 5 minutes, minimum 1 minute), on wake from sleep, and on demand. |
| F9 | Notifications for: new security update, CI changed to failed, new agent-prepared pull request. Each event notifies once. Each kind can be switched off. |
| F10 | Ignore list: hide a repository or a single package. Hidden items do not count. |
| F11 | Offline and error states: keep the last known list, show its age, and show one clear error line. Never show an empty list because a request failed. |
| F12 | Launch at login, light and dark theme, English and German UI. |
| F13 | Signed auto-update from GitHub Releases, with a manual "Check for Updates…" entry. |

## Domain model

One platform-neutral model lives in the core. Adapters map platform data onto it; the UI knows nothing else.

```swift
public struct UpdatePullRequest: Identifiable, Hashable, Codable, Sendable {
    public let id: PullRequestID          // platform + host + repository + number
    public let repository: RepositoryRef  // host, owner, name, web URL
    public let number: Int
    public let title: String
    public let webURL: URL
    public let author: String
    public let createdAt: Date
    public let updatedAt: Date
    public let isDraft: Bool
    public let origin: Origin             // .dependabot, .renovate, .agent, .unknown
    public let updates: [PackageUpdate]   // one or more (grouped updates)
    public let updateType: UpdateType     // highest of all contained updates
    public let isSecurity: Bool
    public let ci: CIStatus               // .passing, .failing, .pending, .none
    public let review: ReviewState        // .approved, .changesRequested, .reviewRequired, .none
    public let mergeable: Mergeable       // .clean, .conflicting, .unknown
    public let agent: AgentInfo?          // from the agent convention, if present
}

public struct PackageUpdate: Hashable, Codable, Sendable {
    public let ecosystem: String?         // composer, npm, cargo, github-actions, docker, ...
    public let name: String
    public let from: String?
    public let to: String?
}

public enum UpdateType: String, Codable, Sendable {
    case major, minor, patch, digest, unknown
}
```

### Classification rules

A pull request is a dependency update when at least one rule matches. Rules are checked in this order; the first match sets `origin`.

1. **Agent:** it carries the agent label or its head branch starts with the agent prefix (see Agent convention).
2. **Dependabot:** author is `dependabot[bot]`, or head branch starts with `dependabot/`.
3. **Renovate:** author is `renovate[bot]` or a configured self-hosted Renovate account, or head branch starts with `renovate/`.
4. **Unknown:** it carries the label `dependencies`.

A head branch counts only when it is in the repository itself. Anyone can open a pull request from a fork and name its branch freely, so for such a pull request the branch parts of rules 1 to 3 do not apply; the author and the labels do (ADR 0027).

### Parsing rules

- Package and versions come from structured data first: Dependabot's commit-message metadata block and Renovate's pull request body table. The title is the fallback.
- `updateType` is computed from `from` and `to` with semantic-version comparison. Non-semver values (digests, dates, commit hashes) give `Digest` or `Unknown`.
- `isSecurity` is true when the pull request carries a `security` label, when an open Dependabot alert of its repository links to it, or when Renovate adds its vulnerability marker.
- Parsing must never fail a refresh. Unparseable pull requests are shown with their title and `Unknown` values.

## Architecture and tech stack

Maintenance Watcher is a native Swift app for macOS. It keeps the split that [Sandbox Watcher](https://github.com/thorsten/sandbox-watcher) uses, a core library with an adapter contract and a thin shell around it, but not its technology: no Tauri, no web view, no Node or Rust toolchain.

| Path | Responsibility |
| --- | --- |
| `Packages/MaintenanceCore` | Swift package, target `MaintenanceCore`: domain model, `PlatformAdapter` protocol, classification and parsing, sorting, counter logic, change detection for notifications, mock adapter. Foundation only; no AppKit, no SwiftUI. |
| `Packages/MaintenanceCore`, target `GitHubAdapter` | GitHub adapter (v1). |
| `Packages/MaintenanceCore`, target `GitLabAdapter` | GitLab adapter (M7, delivery 2), with its own GraphQL client. |
| `Packages/MaintenanceCore`, target `AzureDevOpsAdapter` | Azure DevOps adapter (M7, delivery 3), with its own REST client that sends GET only. |
| `Packages/MaintenanceCore`, target `AdapterSupport` | Helper code the three adapters share (ADR 0025). Sends no request and knows no platform. |
| `App` | Xcode app target: menu bar item and counter, popover, settings, keychain and `gh` lookup, scheduler, notifications, updater. Uses the package and holds no business logic. |
| `Packages/MaintenanceCore/Tests` | Unit tests and recorded API responses as fixtures. |
| `site` | Website and the update feed. |
| `docs` | This specification, the agent convention and architecture decision records. |

### Adapter contract

```swift
public protocol PlatformAdapter: Sendable {
    var platform: Platform { get } // .gitHub, .gitLab, .azureDevOps
    func checkAuth() async throws -> AccountInfo
    func refresh(in scope: Scope) async throws -> RefreshResult // the list, and what the refresh found out
}
```

`listUpdatePullRequests(in:)` returns the list of a refresh alone. An adapter keeps nothing between two refreshes; what a refresh found out comes back with its list (ADR 0028). Each adapter also says how an account on its platform is set up (`AccountRules`: host, login, the form of a repository path, what the platform reports), so that the app holds no such knowledge.

The protocol has no write methods. This is deliberate and must stay so (see Auth, security and privacy).

### Rules

- All platform knowledge stays inside the adapter. Core and UI use only the domain model.
- The core is pure and testable: given a previous and a current list, it returns the counter and the notification events.
- UI is SwiftUI. Use `MenuBarExtra` in window style for the menu bar item and its popover. Drop to AppKit (`NSStatusItem`, `NSPopover`) only where SwiftUI cannot do what the UI section asks, and record that in an ADR.
- View models hold the state, depend on the adapter protocol and are testable with the mock adapter. Views contain no logic.
- Swift 6 language mode with strict concurrency checking. Use async/await throughout.
- Dependencies come through Swift Package Manager only and are pinned. Sparkle is the only expected runtime dependency; adding another needs an ADR.
- Tooling: current Xcode, SwiftLint, swift-format, Conventional Commits checked by a `commit-msg` hook written as a shell script, GitHub Actions pinned to commit SHAs, Dependabot for actions and Swift packages.
- Targets: macOS on Apple silicon only. The minimum macOS version is 26 (ADR 0001).
- Build environment: the app target builds only on macOS with Xcode. The `MaintenanceCore` target must also build and pass `swift test` on Linux, so that an agent in a Linux container can work on it. The adapter target may be macOS-only if networking differences on Linux cost time.

## GitHub adapter

The adapter uses the GitHub GraphQL API with one light search per owner and fetches only the update pull requests in full (ADR 0013), so a refresh sends no request per repository; what it costs is in ADR 0026.

- **Query:** `search(type: ISSUE, query: "is:pr is:open archived:false user:<owner>")`, paginated with cursors. Owners are the account itself and every organisation it is a member of, minus those switched off in Settings. Single extra repositories use `repo:<owner>/<name>`.
- **Fields per pull request:** number, title, URL, body, draft flag, created and updated time, author login, head branch name, labels, review decision, the viewer's latest review, mergeable state, and the status check rollup of the last commit.
- **Classification happens client-side** on the fetched list. Do not rely on search qualifiers for bots, because agent pull requests have a human or app author.
- **Rate limits:** request the `rateLimit` object with every query. When remaining points fall below a threshold, stretch the interval and show a note. On a rate-limit or abuse response, back off until the reset time.
- **Errors:** map to `AdapterError (auth, rateLimited, network, unexpected)`. A failed refresh keeps the previous list (F11).
- **GitHub Enterprise Server:** the host is configurable per account. Default is `github.com`.
- **Field names:** verify every GraphQL field against the current schema before use and record the query in `docs/`. Do not write the query from memory.

The mock adapter returns a fixed, varied list (all origins, update types and CI states). A launch argument `--mock` starts the app with it, and it backs every SwiftUI preview.

**Security updates:** the adapter reads the open Dependabot alerts of each repository and marks the pull request that an alert links to as a security update. This needs read access to Dependabot alerts. Without that permission the adapter falls back to the `security` label, and Diagnostics reports the missing permission. Verify the exact API fields before use. Renovate is not in use on the owner's repositories today; its detection stays in the core and is tested with fixtures only.

## GitLab adapter

Added in M7, delivery 2 (ADR 0022). The target `GitLabAdapter` has its own GraphQL client and reads one endpoint, `POST https://<host>/api/graphql`, with the token as a bearer header. Only `https` on port 443 without a path prefix is supported. The lowest version is GitLab 18.0 Community Edition; every field was checked in GitLab's source at tag `v18.0.0-ee` outside `ee/`, and the queries are recorded in [GITLAB-QUERIES.md](GITLAB-QUERIES.md).

- **Discovery:** the projects the account is a member of (`projects(membership: true)`): through a group, a subgroup or the project itself, and the account's personal projects. An owner is the first part of a project's full path. Owners can be switched off individually. An extra repository is read even when its group is off. Archived projects and forks are dropped unless the scope includes them.
- **Merge requests:** all open merge requests of those projects, read in pages and filtered in the app. `OriginClassifier` drops what is no dependency update before details and notes are read. The cost grows with the number of member projects and their open merge requests; Diagnostics shows both and the request count.
- **Complexity:** GitLab limits the complexity of a query. The adapter asks for two projects of 50 merge requests per request and 50 merge requests per notes request. When GitLab refuses a query as too complex, it reads once more, one project per request with half the page size, and Diagnostics says so.
- **Mapping:** the number is the merge request's `iid`; the owner is the namespace path (`group/subgroup`) and the name the project's path. The author is the user name. CI comes from the head pipeline: success is passing, failed is failing, the waiting and running states (including manual and scheduled) are pending, everything else is none. Review, in this order: approved by the account's user, then changes requested by the account's user as reviewer, then review required when `approved` is false, else none. With approval rules on Enterprise Edition `approved` is false while required approvals are missing; on Community Edition, and on Enterprise Edition without the approval feature, it is false only while nobody has approved, so one approval by anyone turns "review required" into none (ADR 0022). The counter does not depend on it. Conflicts come from `conflicts`; while GitLab has not checked, the state is unknown. The security flag comes from the label `security` and `[security]` in a Renovate title; there are no linked alerts. Dependabot commit messages are not read.
- **Notes:** the agent's status comment is read only for agent merge requests whose source and target project are the same.
- **Errors:** 401 and 403 are `auth`; 429 is `rateLimited`, with the reset from `Retry-After` or `RateLimit-Reset` when plausible and at most one hour; no connection, a timeout and a TLS failure are `network`; anything else is `unexpected`, without a token and without a response body. The client follows no redirect.
- **No budget and no token rights:** GitLab reports neither in GraphQL. The adapter is no `RateLimitReporting`, and the hint "token can also write" does not appear.
- **Nested groups:** a repository's full name is its full path, with two or more parts. Wherever a full name is split, it is split at the last slash. Extra repositories of a GitLab account are full project paths.

## Azure DevOps adapter

Added in M7, delivery 3 (ADR 0024). The target `AzureDevOpsAdapter` has its own REST client that can send a GET and nothing else. It reads `https://dev.azure.com/<organisation>/`, with the token as HTTP Basic (`:<token>`) and `api-version` in every query. Only organisations in the cloud are supported, one account per organisation; the organisation is the account's login. The requests are recorded in [AZURE-DEVOPS-REQUESTS.md](AZURE-DEVOPS-REQUESTS.md). **The adapter was built from Microsoft's REST reference, version 7.1; nothing was run against a real organisation.** The assumptions that are still unconfirmed are listed in ADR 0024, and the owner's checklist run is the acceptance.

- **Discovery:** the repository list of the organisation, one request. An owner is a project. Projects can be switched off individually. An extra repository is entered as `project/repository` and is read even when its project is off. Disabled repositories (what "archived" means here) and forks are dropped unless the scope includes them.
- **Pull requests:** the active pull requests of each project, in pages. `OriginClassifier` drops what is no dependency update before details are read. For each update pull request the adapter reads the pull request itself and its policy evaluations; for agent pull requests that do not come from a fork it reads the threads. Diagnostics shows the counts and the request count.
- **Mapping:**

| Snapshot | Azure DevOps |
| --- | --- |
| owner, name | `<organisation>/<project>`, the repository's name; the full name has three parts |
| number | `pullRequestId` |
| title, body | `title`; `description` from the detail request (the list cuts it) |
| link | built from organisation, project, repository and id, each part percent-encoded |
| author, branch | `createdBy.displayName`; `sourceRefName` without `refs/heads/` |
| labels, draft | the label names; `isDraft` |
| CI | from the policy evaluations of a build validation: failing when one is rejected or broken, else pending when one is queued or running, else passing when one is approved, else none. Status checks do not count yet (their policy type id is unconfirmed) |
| review | approved when the account's id voted 10 or 5; changes requested when it voted -5 or -10; review required when a reviewer policy is not met; else none. A vote through a group is not looked at |
| conflicts | `mergeStatus`: `conflicts` conflicting, `succeeded` clean, else unknown |
| security | the label `security` and `[security]` in a Renovate title; there are no linked alerts |
| comments | the text comments of the pull request's creator, matched by identity id, for agent pull requests not from a fork |

- **Errors:** 401, 203 and every redirect are `auth` and end the refresh; so is a 403 on the identity or the repository list. A 403 or a 404 on one project's list, one detail, one evaluations request or one thread request is a partial error, and a 404 on a detail leaves the pull request out. Any other failure of those requests (a 500, an answer that does not decode) ends the refresh and the last list stays. A 404 for the organisation is `unexpected` and names it. 429 is `rateLimited`, with the reset from `Retry-After` when plausible and at most one hour. No connection, a timeout and a TLS failure are `network`. The client follows no redirect.
- **Budget:** the `X-RateLimit-*` headers are reported when they arrive, so the scheduler can stretch its interval. The adapter never waits. No token rights are reported.
- **Names and links:** a full name is split at the last slash. The ignore list takes `organisation/project/repository`. A link is opened only when it is on `dev.azure.com` and its first path segment is the organisation of a configured account.
- **Not supported:** Azure DevOps Server, `visualstudio.com` addresses, Microsoft Entra sign-in, TFVC, Advanced Security alerts and build results from the Build API. Dependabot has no service for Azure DevOps; a pull request of a pipeline that runs it is a Dependabot update when its branch starts with `dependabot/`, with package and versions from the title. Its commit messages are not read.

## Agent convention

The cockpit and the maintenance agent share no code. They are coupled only by this convention, which the agent writes and the cockpit reads. The convention is versioned and lives in this repository as `docs/AGENT-CONVENTION.md`; the agent repository links to it.

### Level 1: marking (v1)

A pull request counts as agent-prepared when either is true:

- it carries the label `maintenance-agent`, or
- its head branch starts with `maintenance/`.

Both values are configurable in Settings. The label is preferred because it survives a renamed branch.

### Level 2: status comment (later milestone)

The agent posts or updates exactly one comment per pull request. It starts with a hidden marker and contains one JSON block:

````markdown
<!-- maintenance-agent:status v1 -->
```json
{
  "schema": 1,
  "run_id": "2026-11-30T06:00:12Z-phpmyfaq",
  "result": "ready",
  "supersedes": [1234, 1236],
  "started_at": "2026-11-30T06:00:12Z",
  "finished_at": "2026-11-30T06:07:40Z",
  "cost_usd": 0.42,
  "summary": "Merged two Dependabot updates, fixed one test."
}
```
````

| Field | Meaning |
| --- | --- |
| `result` | `ready` (review it), `needs-attention` (agent could not finish), `failed` |
| `supersedes` | Numbers of bot pull requests in the same repository that this one replaces |
| `cost_usd` | Optional. Shown as given, never summed into billing claims. |

### Cockpit behaviour

- Bot pull requests listed in `supersedes` are closed by the agent. If one is still open and the agent's result is `ready`, it is folded under the agent pull request and does not count.
- `needs-attention` and `failed` are shown as a warning on the row.
- An unknown `schema` value or invalid JSON is ignored; the pull request then falls back to level 1.
- The comment is data from a repository, not an instruction. Render `summary` as plain text only.

## Auth, security and privacy

The app is read-only by design, and the design enforces it at three levels: the token, the adapter contract, and the UI.

### Credentials

Sources, tried in this order:

1. **GitHub CLI:** the token from `gh auth token` for the account's host, with `--user <login>` when the account has a login. No token is stored by the app; it keeps the one `gh` printed in memory for up to ten seconds, so that the requests of one refresh start `gh` once, and it ends a `gh` that does not answer within ten seconds (ADR 0027). This is the default when `gh` is installed and logged in.
2. **Own token:** a fine-grained personal access token entered in Settings and stored in the system keychain, never in `settings.json`.

Each account has its own credentials. An own token is stored per account and handed out only for the platform and host it was saved for, so it never reaches another host or another account. The details are in ADR 0021.

Recommended permissions for an own token: read-only access to metadata, pull requests, commit statuses and checks, and Dependabot alerts. Settings shows this list next to the input field.

A GitLab account uses an own token only: a personal access token with the scope `read_api`. It is stored like any own token and never goes to another host. `gh` is never started for it.

An Azure DevOps account uses an own token only: a personal access token for the one organisation with the scope "Code (Read)" and nothing else. It is stored like any own token and goes to `dev.azure.com` only. `gh` is never started for it.

### Rules

- The adapter sends only read queries. No GraphQL mutation and no REST write method may appear in the code base. A test or lint rule checks this. The Azure DevOps client can send only a GET.
- If the token has write scopes, the app works but shows a hint that a read-only token is sufficient.
- Tokens never appear in logs, error messages, crash output or the UI.
- Pull request titles, bodies, labels and comments are untrusted input. Render them as plain text; never as HTML and never as Markdown with raw HTML enabled.
- Only `https` URLs on the host of a configured account are opened in the browser.
- The app runs with the hardened runtime. It starts no process other than `gh auth token`, and it reads and writes files only in its own Application Support, Caches and Logs directories.
- `gh` is looked up at the usual Homebrew locations and at a path set in Settings, because an app started from Finder does not inherit the shell's `PATH`.

### Privacy

The app talks to the hosting platforms of the configured accounts and to GitHub for update checks and downloads, and to nothing else. Update checks can be switched off. No telemetry. The cache holds pull request metadata only and is stored in the app's data directory.

## UI

The app lives in the menu bar and has no Dock icon. One popover carries the list. Settings is a window of its own (ADR 0023).

### Menu bar icon

- Template icon that adapts to light and dark menu bars, with the counter as text next to it.
- States: normal, attention (a security update or failed CI is in the list), error (last refresh failed), refreshing.
- Left click toggles the popover. Right click opens a menu: Refresh, Settings…, Check for Updates…, Quit.

### Popover

- Header: total count, time of last refresh, refresh button, filter toggle.
- Body: repositories as collapsible groups with their count. Groups without updates are hidden.
- Row: package and version change (`symfony/console 7.3.1 → 7.3.2`), update type badge, CI status, age, origin, security marker. Grouped updates show the number of packages and expand on click.
- Status is never shown by colour alone: each state has an icon or a text label as well.
- Keyboard: arrow keys move, Enter opens the pull request, `Cmd+R` refreshes, `Cmd+F` focuses the filter, Esc closes.
- Empty state: one line, "No open dependency updates." Error state: the last list and, for each failed account, one line with the account, the error and the age of its list ("no list yet" when it has none). The menu bar item shows the error state as soon as one account fails. The host appears in a group heading only when the same owner and name exist on two hosts.

### Settings

Settings is a window with a sidebar and one pane per area (ADR 0023). It opens from the gear in the popover, from "Settings…" in the right-click menu and with Command-comma while the app is active (the popover or the Settings window has the focus; there is no global shortcut). The app has no Dock icon, so opening it activates the app and brings the window to the front. Opening it again keeps what was typed. The default size is 980 by 680 points, the minimum 860 by 560; the window can be resized and remembers its frame.

Changes are collected in a draft and applied together. "Save" (Return) checks the draft, stores a token typed for the selected account under the connection just saved, and closes the window; if an account cannot be saved, the window stays open on the Accounts pane with that account selected and the reason under the field it is about, and no token is stored. If the keychain refuses the typed token, the rest is saved, the window stays open with the token still in the field and says so. "Cancel" discards the draft without asking. The close button, Command-W and Escape close at once when nothing is unsaved (a typed token counts as unsaved), and otherwise ask: Save, Discard, Cancel. Adding or removing an account, saving or removing a token (after a confirmation) and the update switch apply at once. The filter and the ignore actions of the list apply at once too, also while Settings is open. A typed token is never kept after Cancel, after another account is selected or after the window is closed. The problem line for an unreadable or newer `settings.json` shows above every pane.

| Pane | Options |
| --- | --- |
| Accounts | A list of accounts with add and remove; the last one cannot be removed. For the selected account, "Connection": platform, host, login (optional), credential source and `gh` path (GitHub), the token, connection test with the account name. "Scope": owners and organisations, extra repositories, include forks, include archived. An account of an unknown platform shows one line that this version cannot use it. |
| Refresh | "Schedule": interval, refresh on wake. "Ignored": ignored repositories and packages, for all accounts |
| Notifications | Security updates, CI failed, agent-prepared; each on or off |
| Agent | Label name, branch prefix |
| General | Language (system, English, German), theme, launch at login, update check, log level |
| Diagnostics | Run diagnostics, copy the report, the names switch, the report per account |

Settings are stored as `settings.json` in the app's config directory. Unknown keys are preserved on write, also inside an account's entry; an entry of `accounts` the app cannot use (without an id, a duplicate) stays in the file and is reported in Diagnostics (ADR 0029). The file carries `accounts`, a list; each entry has `id`, `platform`, `host`, `login`, `credential_source`, `gh_path` and its own `scope` (`excluded_owners`, `extra_repositories`, `include_forks`, `include_archived`). The ignore list, filters, notifications, agent rules and interval are global.

Both `settings.json` and the cache carry a `schema_version`. The app migrates older versions on start and keeps a backup of the previous file. A newer, unknown version is left untouched and reported, never overwritten. A corrupt cache is discarded and rebuilt; corrupt settings are reported and never silently reset.

### Notifications

System notifications with repository and package in the text. A click opens the pull request. The app remembers which events it has notified, so a restart does not repeat them. The first refresh after installation notifies nothing.

### Visual design

- The app looks native on macOS: system font, system accent colour, standard spacing, light and dark from the system.
- **Menu bar glyph:** a single-colour template image that stays legible at menu bar size. No colour in the glyph itself; states are shown by a small badge or a variant shape.
- **App icon:** an original, simple mark that hints at the name, drawn as SVG and kept in `media/`. Do not copy any existing app icon. It should look related to Sandbox Watcher's icon but clearly distinct.
- The popover is dense and scannable: one line per pull request, about ten rows visible without scrolling.
- Propose two icon directions as SVG in M3 and let the owner choose.

### Diagnostics

The Settings window has a Diagnostics pane with a "Run diagnostics" button, as Sandbox Watcher does. It answers why no pull requests show up.

- One block of checks per usable account, named "Account 1", "Account 2" in order (the number the log uses), or by host and login with "include names". The checks: `gh` found and logged in, token valid and for which account, host reachable, owners discovered, repositories found, pull requests fetched and how many were classified as updates, rate limit remaining, last error.
- The result can be copied as text. It contains no token, no pull request body and no private repository name unless the owner opts in. Switching that opt-in on or off and saving drops a report made before, so a copy never carries names that are switched off.
- The app writes a rotating log file in its log directory. The level is configurable. Tokens and pull request bodies are never logged.
- `docs/TROUBLESHOOTING.md` explains the common failures and refers to this pane.

## Testing and acceptance criteria

Build test-first where the logic is pure. The core must be fully testable without network access and without AppKit or SwiftUI.

### Test levels

- **Core unit tests:** classification, title and body parsing, update type calculation, sorting, counter, supersede folding, change detection for notifications. Table-driven, with real-world titles from Dependabot and Renovate, including grouped updates, digests, monorepo paths and non-semver versions. They run with `swift test` on macOS and on Linux.
- **Adapter tests:** the GitHub adapter runs against recorded fixtures through a stubbed `URLProtocol`. Cover pagination, empty results, rate limiting, expired token, network failure and malformed data.
- **View model tests:** list, filters, empty and error states, driven by the mock adapter. Every UI state also has a SwiftUI preview.
- **Read-only check:** a test fails when the code base contains a GraphQL mutation or a non-GET REST call to a hosting platform.
- **Manual check:** one documented run against the real account before each release, recorded in `docs/`. The menu bar item, the popover and notifications are checked by a person on a Mac, from a checklist in `docs/`.

### Acceptance criteria for v1

- [x] With a valid `gh` login and no further setup, the app shows the open update pull requests of the account's own repositories within one refresh.
- [x] The counter equals the number of open, non-draft update pull requests not yet approved by the owner, minus ignored and superseded ones (F5, F10).
- [x] Dependabot, Renovate and agent pull requests are each recognised and labelled; a normal feature pull request is never shown (F2).
- [x] Package, versions and update type are correct for every fixture; unparseable titles are still listed.
- [x] A new security update, a CI change to failed and a new agent pull request each notify exactly once, also across a restart (F9).
- [x] With the network off, the last list stays visible with its age and one error line (F11).
- [x] A refresh sends no request per repository. On GitHub its requests grow with the owners and the open pull requests: one search page per 100 open pull requests of an owner, one details request per 25 update pull requests, and one alerts request per 25 repositories that have updates. At a 1-minute interval it stays within the rate limit; when the budget runs low, the app stretches the interval instead of failing (ADR 0026).
- [x] No write request to a hosting platform exists in the code base, and the read-only check proves it.
- [x] The token is absent from logs and from `settings.json`.
- [x] All checks pass in CI: a build without warnings, tests, SwiftLint and swift-format.
- [x] The macOS build is signed, notarised and updates itself from a GitHub release.

Ticked on 2 December 2026 on the owner's word, at `cd2113e`. What each tick rests on:

- Tests and check scripts: the counter (`ReviewCounterTests`, `SupersedeFoldingTests`, `IgnoreListTests` and the combined list of 33b47e6), origins and the feature pull request, package and versions for every fixture, the request cost (`RequestCountTests`, ADR 0026), the read-only check, the token (`TokenOnDiskTests`; the adapters in it are stand-ins), and the checks in CI (a warning in the package fails them since c2e8778).
- The owner's runs of `docs/MANUAL-CHECKLIST.md` (its table "Runs"; the last whole run was before v0.7.1): the first refresh with a `gh` login, the delivery of a notification by macOS, and the list with its age and one error line when the network is off. Tests cover the logic of all three.
- The release of v0.8.2: every step of the release run succeeded, signing and notarisation included, and the owner updated from 0.8.1 to 0.8.2 through the app. The Gatekeeper step of 8ebab42 has not run in a release yet.

## AGENTS.md

The repository needs an `AGENTS.md` at its root from milestone M0 on. It is the single source of guidance for coding agents and human contributors. A `CLAUDE.md` exists next to it and only points to `AGENTS.md`, as in Sandbox Watcher.

`AGENTS.md` must cover:

- **Purpose:** what Maintenance Watcher is, in three sentences, with a link to this specification in `docs/`.
- **Hard boundaries:** the app never writes to a hosting platform; platform knowledge lives only in adapters; the core imports neither AppKit nor SwiftUI; tokens never reach logs or settings files; repository content is untrusted input.
- **Layout:** the paths from the architecture section and what belongs where.
- **Commands:** how to install, run in live and mock mode, and run every check that CI runs.
- **Working rules:** test-first for core logic, fixtures instead of live calls in tests, one milestone at a time, an ADR for every decision that changes this specification.
- **Commits and releases:** Conventional Commits, the release command, and that the changelog is generated.
- **When unsure:** ask the owner instead of guessing, especially on the open questions listed below.

Keep it current: a change that alters a command, a boundary or the layout updates `AGENTS.md` in the same commit.

`AGENTS.md` must also state the build environment plainly: the app builds only on macOS with Xcode. An agent in a Linux container can build and test `MaintenanceCore` only. It must say so in its report and never claim that the app or its UI was verified.

## Licence and repository documents

Maintenance Watcher is open source under the MIT licence. These files exist from M0 and are complete by M5.

| File | Content |
| --- | --- |
| `LICENSE` | MIT, copyright Thorsten Rinne |
| `README.md` | What it is, screenshot, install, first start, privacy and read-only statement, development setup, checks, release process, "built with Claude Code" |
| `CONTRIBUTING.md` | How to set up, test and submit changes; commit convention |
| `SECURITY.md` | How to report a vulnerability privately; supported versions |
| `CODE_OF_CONDUCT.md` | Contributor Covenant |
| `CHANGELOG.md` | Generated from the commit history; never edited by hand |
| `docs/TROUBLESHOOTING.md` | Common failures and the Diagnostics pane of the Settings window |
| `docs/AGENT-CONVENTION.md` | The interface to the maintenance agent |
| `docs/adr/` | One record per architecture decision |

## Release, signing and updates

A `Release` workflow runs on tags `v*` on a macOS runner. It archives the app with Xcode, signs it with Developer ID, notarises and staples it, packs a `.dmg`, signs the update for Sparkle, updates the update feed on the website and publishes a GitHub release with generated notes.

### Secrets

The owner creates and stores every secret. Never generate, print, log or commit a key or certificate. If a secret is missing, the workflow builds unsigned and says so.

| Secret | Purpose |
| --- | --- |
| `APPLE_CERTIFICATE`, `APPLE_CERTIFICATE_PASSWORD` | Developer ID Application certificate as base64 `.p12`, and its password |
| `APPLE_SIGNING_IDENTITY` | Name of the signing identity |
| `APPLE_ID`, `APPLE_PASSWORD`, `APPLE_TEAM_ID` | Notarisation with an app-specific password |
| `APPLE_API_ISSUER`, `APPLE_API_KEY`, `APPLE_API_PRIVATE_KEY` | Alternative: notarisation with an App Store Connect API key |
| `SPARKLE_PRIVATE_KEY` | Signing of update archives for Sparkle |
| `HOMEBREW_TAP_TOKEN` | Write access to the tap repository only, for the cask update |

### Rules

- Updates use Sparkle 2 with signed update archives. Check Sparkle's current documentation for key handling, feed format and tooling before wiring it up; do not write this from memory.
- Maintenance Watcher gets its own Sparkle key pair. Do not reuse the key of another app. The public key goes into the app's `Info.plist`.
- The README must warn that losing the private key means existing installs can no longer verify updates, and that the owner keeps a backup outside GitHub.
- The update feed is a static file on the GitHub Pages site, generated by the release workflow.
- The bundle identifier is `info.rinne.maintenance-watcher`.
- The app checks for updates on start and on a schedule, verifies the signature before installing, and offers "Check for Updates…" in the menu. The check can be switched off.

### Homebrew

Besides GitHub Releases, Maintenance Watcher is installable as a Homebrew cask from a tap repository owned by the owner. The tap's name is agreed with the owner in M5.

- The release workflow updates the cask's version and checksum after a release is published. This needs a token with write access to the tap repository only, stored as a repository secret by the owner.
- The cask declares that the app updates itself, so Homebrew does not fight the built-in updater.
- README and website show both ways to install.
- This write access belongs to the release workflow. It does not change the rule that the app itself never writes to a hosting platform.

## Website

Maintenance Watcher gets a small static project site, published with GitHub Pages from a `site/` folder by a `Pages` workflow, as Sandbox Watcher does. It is part of milestone M5.

- **Content:** one page with a one-line description, a screenshot of the popover in light and dark, the three main features, a download button that links to the latest GitHub release, the read-only and privacy statement, and links to the repository and the agent convention.
- **Languages:** English and German, chosen by the browser language with a manual switch.
- **Technology:** plain HTML and CSS with a minimal build step at most. No framework, no tracking, no cookies, no external fonts or scripts.
- **Quality:** responsive down to phone width, accessible to WCAG 2.1 AA, and a valid page without JavaScript.
- **Address:** the default GitHub Pages address. No custom domain is planned.

## Milestones

Each milestone ends with a working, tested state and a tagged release. Do them in order; do not start a milestone before the previous one passes its checks.

1. **M0, scaffold.** Xcode project and the `MaintenanceCore` package, tooling, CI on a macOS runner, hooks, `AGENTS.md`, mock adapter, and a menu bar app that starts and shows a counter and a popover from mock data. Record the first decisions as ADRs.
2. **M1, core.** Domain model, classification, parsing, update type, sorting, counter, change detection. All as unit tests against fixtures; no network.
3. **M2, GitHub adapter.** Auth through `gh`, GraphQL query, pagination, rate limit handling, Dependabot alerts, error mapping, fixture tests.
4. **M3, menu bar and list.** Counter, popover with grouped list, open in browser, manual and scheduled refresh, offline state. First release usable day to day.
5. **M4, settings and notifications.** Scope, ignore list, filters, own token in the keychain, notifications with deduplication, launch at login, diagnostics, English and German.
6. **M5, release quality.** Signing, notarisation, Sparkle updates, Homebrew cask, website (see Website), README, troubleshooting, the read-only check in CI. This is v1.0.
7. **M6, agent status.** Level 2 of the agent convention: status comment, supersede folding, warnings.
8. **M7, more hosting platforms.** Three deliveries, each with its own release:
    1. **Several accounts, GitHub only.** Built (ADR 0021).
    2. **GitLab adapter, including self-hosted instances.** Built (ADR 0022); accepted by the owner on 2 December 2026, after he ran the section "GitLab" of the manual checklist on an Enterprise Edition instance.
    3. **Azure DevOps adapter, cloud organisations.** Built (ADR 0024); accepted by the owner on 2 December 2026, after he ran the section "Azure DevOps" of the manual checklist with v0.8.0.

## Decisions

The owner decided these on 30 November 2026. Treat them as fixed; changing one needs an ADR. The row "Accounts" was added by ADR 0021.

| Topic | Decision |
| --- | --- |
| Write access | None. The app only displays; review and merge happen on the platform. |
| Relation to the agent | Separate repository. Coupled only through the agent convention. |
| Name | Maintenance Watcher |
| Bundle identifier | `info.rinne.maintenance-watcher` |
| Technology | Native Swift: SwiftUI app, core as a Swift package. No Tauri, no web view. |
| Licence | MIT |
| Platforms | macOS on Apple silicon only |
| Distribution | GitHub Releases with Sparkle updates, plus a Homebrew cask |
| Counter | All open, non-draft update pull requests not yet approved by the owner, whatever their CI status |
| Default scope | The account's own repositories plus every organisation it is a member of |
| Security detection | Dependabot alerts, with the `security` label as fallback |
| Update bots | Dependabot only today; Renovate detection is kept and tested with fixtures |
| Agent marking | Label `maintenance-agent` or branch prefix `maintenance/`; either is enough |
| Replaced bot pull requests | The agent closes them; folding is only a safety net |
| Website | GitHub Pages at the default address, no custom domain |
| Accounts | Any number, also several on one host. One list, one counter. A failed account keeps its last list. Ignore list, filters, notifications, agent rules and interval are global (ADR 0021). |

## Open questions

Decide these with the owner before the milestone named in brackets. Do not guess; ask.

- [x] **Name collisions.** A web search on 30 November 2026 found no app of this name. The owner confirmed on 2 December 2026 that the name stands. (M0)
- [x] **Minimum macOS version.** macOS 26 (ADR 0001). (M0)
- [x] **App icon.** The owner approved the app icon and the menu bar glyph as shipped, on 2 December 2026. (M3)
- [x] **Homebrew tap.** `thorsten/homebrew-tap` (ADR 0016), confirmed by the owner on 2 December 2026. (M5)
