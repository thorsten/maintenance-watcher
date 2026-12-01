# Several accounts at once (M7, delivery 1)

- Date: 1 December 2026
- Status: approved by the owner on 1 December 2026
- Milestone: M7, "more hosting platforms". M7 is cut into three deliveries, each with its own release:
  1. **Several accounts, GitHub only** (this document).
  2. GitLab adapter, including self-hosted instances (own design).
  3. Azure DevOps adapter (own design).

## Intent

The owner maintains repositories on GitHub and at least fifteen projects on one or more GitLab instances. He wants one list and one counter for all of them. Today the app knows exactly one account: one host, one adapter, one token, one cache, one error state. Before a second platform can be added, the app has to hold several accounts at the same time. This delivery does that with the only adapter that exists, so the change can be released and used (a second GitHub account, or GitHub Enterprise Server next to github.com) before any GitLab code is written.

## Goals

- Any number of accounts, each with its own platform, host, credentials and scope.
- More than one account on the same host, for example a private and a work account on github.com.
- One list, one counter, one attention state over all accounts.
- An account that fails does not damage the rest: its last list stays, the others are fresh, and the owner sees which account failed and why.
- An existing installation keeps working without any action: settings, token, cache and notification ledger carry over.
- The rules for merging and partial failure live in `MaintenanceCore` and are tested with `swift test` on Linux.

## Non-goals

- No GitLab or Azure DevOps code. `Platform` already has the cases; nothing else is added for them.
- No per-account ignore list, filter, notification switches, agent rules or refresh interval. These stay global.
- No per-account counters or separate lists in the popover.
- No change to the read-only boundaries, and no new process: `gh auth token` stays the only one.

## Anti-goals

- A failed account must never make pull requests look closed. That would forget them in the notification ledger and notify again when the account comes back.
- A token must never be reachable from another account, and never end up in `settings.json`, a log or an error.
- The migration must never lose the owner's settings or ask for the token again.

## Constraints

- AGENTS.md hard boundaries apply unchanged. In particular: no business logic in the app, the core is Foundation only and builds on Linux, platform knowledge lives only in adapters, tokens never reach logs or settings.
- Test-first for core logic. Every UI state has a preview backed by the mock adapter. Every text has a key in `L10n`, English and German.
- This design changes the specification (one account becomes many) and ADR 0014 (cache) and ADR 0015 (settings and credentials). It needs a new ADR, 0021.

## Approaches

Three ways to hold several accounts were considered.

**A. A collecting adapter.** A `MultiAccountAdapter` in the core wraps N adapters behind the existing `PlatformAdapter` protocol and returns one merged list. Smallest change: the app stays almost as it is. But the protocol only knows "a list or an error". With one instance down, either everything is an error or the failure is invisible; rate limit and diagnostics per account would need side doors.

**B. Coordination in the app.** `AppController` holds an adapter, an error state and a cache per account, and the list model merges. Per-account state is clean, but the merge rules (partial failure, keep the last list of the failed account) would live in the app. That breaks "no business logic in the app" and cannot be tested on Linux.

**C. Coordination in the core (chosen by the owner).** A type in `MaintenanceCore` runs all adapters at the same time and returns one result per account plus the merged list, and holds the partial-failure rule. The app only displays. Everything is testable with `swift test` on Linux. It is the largest change to settings, cache and diagnostics, and it is the one that keeps the boundaries.

## Decisions of the owner

- Approach C.
- Several accounts at the same time, several instances at the same time.
- More than one account per host is supported from the start, so no second migration is needed later.
- M7 is cut into the three deliveries above.
- A pull request that two accounts both see is shown once: the fresher copy wins over the older one, and it counts as approved when any of the owner's accounts approved it.
- The playback of 1 December 2026 was approved as a whole: accounts carry platform, host, credential source and scope; ignore lists, filter, notifications, agent rules and interval stay global; all accounts refresh in one pass; a failed account keeps its last list; a rate-limited account is skipped until its reset; one list and one counter; one error line per failed account; the menu bar item shows the error state as soon as one account fails; diagnostics and "test connection" per account; an account list in Settings.

## Design

### Accounts

An account is identified by an id that never changes. The id is the key for the keychain entry, the cache and the per-account state. The host is not a key any more. The account that exists today, and the default account of a fresh installation, get the fixed id `primary`, so the id is the same on every launch even before a settings file exists. Every account added later gets a UUID string, which is saved with the settings in the same step.

```swift
// MaintenanceCore
public struct AccountID: Hashable, Codable, Sendable { public let rawValue: String }
```

`settings.json` gets `accounts`, a list, instead of `account`:

| Field | Meaning |
| --- | --- |
| `id` | The account's id |
| `platform` | `github` today. An unknown value keeps the entry in the file but the account is not used. |
| `host` | `github.com` or the host of an instance |
| `login` | Optional. The account name on the host. Needed to tell two accounts on one host apart; passed to `gh auth token --user`. Empty means the host's active `gh` account. |
| `credential_source` | `automatic` (the CLI first, then the own token) or `token` |
| `gh_path` | As today |
| `scope` | `excluded_owners`, `extra_repositories`, `include_forks`, `include_archived` |

`ignored_repositories` and `ignored_packages` stay where they are, global. The settings file gets `schema_version: 2`.

Two accounts may not have the same platform, host and login (compared without case). Settings refuses to add such a duplicate.

### Migration

On load, a file without `accounts` and with the old `account` and `scope` is read as one account: it gets the id `primary`, the old host, credential source and `gh` path, an empty login, and the fetch part of the old scope. The file is migrated the way `SettingsStore` migrates today: on start, with a backup of the old file. A missing file gives the default account (`primary`, github.com, automatic) and is not written until the owner changes something, as today.

- **Keychain.** A token is stored under the account id, together with the platform and host it was entered for. It is handed out only while the account still has that platform and host: after the host is edited, the account has no token until the owner enters one. A token therefore never travels to another host, which is what the host key guarantees today.
- **Old keychain entry.** Only the account `primary` reads the old entry under the host name, and only while its host is the one the entry is named after. The first time it is read, it is copied to the new entry. "Remove token" and removing the account `primary` delete both entries, so the button does what it says and no later account can inherit the old token.
- **Cache.** The cache file gets `schema_version: 2` and holds one list with its own time per account id. A version 1 file is read once as the list of the first account.
- **Notification ledger.** Unchanged. Its entries are keyed by `PullRequestID`, which already contains platform and host.

### Refresh in the core

A new type in `MaintenanceCore/Logic` does one pass over all accounts.

```swift
public struct AccountSource: Sendable {
    public let id: AccountID
    public let adapter: any PlatformAdapter
    public let scope: Scope
}

public struct AccountState: Hashable, Sendable {
    public var pullRequests: [UpdatePullRequest]   // the last list that was fetched successfully
    public var fetchedAt: Date?                    // when that was
    public var error: AdapterError?                // of the last pass; nil when it succeeded
    public var rateLimit: RateLimitStatus?
}

public enum AccountRefresh {
    /// Runs every account at the same time. Never throws: a failure is in that account's state.
    public static func run(
        _ sources: [AccountSource],
        previous: [AccountID: AccountState],
        now: Date
    ) async -> [AccountID: AccountState]
}
```

Rules, each one a test:

- Every account runs at the same time. One account's failure, or its slowness, changes nothing about another account's result.
- Success replaces the account's list and time and clears its error.
- Failure keeps the account's previous list and time and sets its error. Any error that is not an `AdapterError` becomes `.unexpected("Unexpected error.")`; its text is never passed on.
- An account whose previous error is `.rateLimited(resetAt:)` with a reset in the future is not asked at all in this pass. It keeps its state.
- An account that is not in `sources` any more is not in the result: its list disappears with it.
- The rate limit is read from adapters that report one, after the attempt, whether it succeeded or not.

A second, small piece merges for display:

```swift
public struct AccountsOverview {
    /// All lists together, in the order of the accounts. A pull request that two accounts both see
    /// (same `PullRequestID`) appears once: see "The same pull request in two accounts".
    public let pullRequests: [UpdatePullRequest]
    /// Accounts whose last pass failed, in the order of the accounts.
    public let failures: [(AccountID, AdapterError)]
    /// The oldest `fetchedAt` among the accounts that have a list: how stale the list on screen can be.
    public let oldestFetch: Date?
}
```

**The same pull request in two accounts.** Two accounts in one organisation see the same pull request, and their copies can differ: one may be from a kept, older list, and "approved by the owner" depends on the account that asked. The copy of the account with the newer `fetchedAt` is shown; with equal times, the one of the earlier account. The owner is one person behind all accounts, so the merged pull request counts as approved when any account's copy says approved, whichever copy is shown. Changes requested by one account and approval by another give approved.

`PullRequestOverview` is used as it is, on the merged list. Folding, counter, attention state and notifications therefore work across accounts without change. Folding stays inside one repository, so it can never cross accounts.

`RefreshPolicy` gets the per-account rate limits and errors and returns the delay to the next pass: the interval, stretched when **every** account that would be asked is low on budget, and never longer than the earliest reset of a skipped account. One account running low does not slow down the others.

### App

- `AppSettings`: `accounts` replaces `account`; `ScopeSettings` is split into the per-account fetch part and the global ignore part. Decoding stays forgiving, as today.
- `CredentialResolver` and `GitHubCLI` take the account instead of a host: the CLI is asked with `--hostname` and, when a login is set, `--user`. The login is validated like the host before it becomes an argument: it must start with a letter or a digit and contain only letters, digits, hyphens and underscores (managed accounts on github.com are named `handle_shortcode`). It can therefore never be read as an option.
- `TokenStoring` is keyed by account id, with the fallback described under Migration.
- `AppController.Dependencies.makeAdapter` takes one account and builds its adapter. The controller builds one `AccountSource` per usable account and hands the list to the model. Changing one account rebuilds only that account's adapter; its cached list is dropped when platform, host or login change.
- `PullRequestListModel` holds `[AccountID: AccountState]` instead of one list, one error and one rate limit. `refresh()` calls `AccountRefresh.run`, then presents the merged list. `error` becomes `failures`; `status` is `.error` when there is at least one failure. `lastRefresh` is `oldestFetch`.
- Links: `LinkPolicy.allows` is asked with the host of the pull request's own account, not with one global host. A link is opened only when an account with that host exists.
- `ListCaching` stores and loads the per-account lists.
- Notifications are computed once per pass from the merged list, as today.
- The log gets the account's position in the list (first, second, …) on refresh events, never its host or login. No new free-text logging.

### What the owner sees

**Popover.** Nothing changes while every account works. For each failed account there is one line above the list; the list below still contains that account's last pull requests.

```
 12  ⟳                                        2 min ago
 ⚠ github.example.com (work): not reachable – list from 09:14
 ─────────────────────────────────────────────────────
 acme/storefront                                      3
   ✓ guzzlehttp/guzzle 7.9.2 → 7.9.3     Security  Patch
```

The line names the account as `host`, with the login in brackets when it is set, then the error in the wording the app already has for it, then the time of that account's list. With no account configured, or none usable, the existing empty and error states are shown.

Two repositories with the same `owner/name` on different hosts are different groups. Their headings show the host in addition when, and only when, the name alone is ambiguous in the current list.

**Settings.** The account section becomes a list of accounts. Selecting one shows what the section shows today for the single account (host, credential source, token field, `gh` path, "test connection", owners with their switches, extra repositories, forks and archived), plus the login field. Below the list: add and remove. Removing asks once and deletes that account's token from the keychain and its list from the cache. The last account cannot be removed.

**Diagnostics.** One block of checks per account, each headed by the account's name as in the error line; the global checks (settings file, updates) once. The copied text follows the existing rule: no host or login unless "include names" is on; accounts are then called "Account 1", "Account 2".

**Mock mode.** `--mock` stays one mock account with the standard list, so the counts in the manual checklist stay valid. Previews get a second mock account for the new states: one account failed with a kept list, and two accounts with a repository of the same name.

### Errors and edge cases

- All accounts fail: the list is the union of the kept lists, the popover shows one line per account.
- An account has never succeeded and fails: it contributes nothing; its line says so without a time.
- A second pass is requested while one runs: ignored, as today.
- An account is added: it is fetched on the next pass, which Settings starts right away. Its pull requests are new to the ledger. To avoid a burst of notifications, the first successful list of an account is recorded in the ledger without notifying, the same way the very first list of the app is today.
- An account is removed: its pull requests leave the list and the ledger at the next pass.
- The same pull request is reachable through two accounts: shown once, the fresher copy, approved when any account approved it.

## Testing

- **Core (Linux and macOS):** `AccountRefresh` with mock adapters: success, failure keeps the list, mixed pass, unknown error is not passed on, rate-limited account is skipped until its reset and asked after it, removed account, concurrency (a slow account does not delay the result's correctness; a failing one does not cancel the others). `AccountsOverview`: order, failures, oldest fetch, and duplicates (fresh before old, approved by any account, equal times). `RefreshPolicy` with several accounts.
- **App:** settings migration from a version 1 file (round trip, forgiving decoding, duplicate refusal); keychain fallback with a stand-in store; cache migration from version 1; model tests for partial failure, error status, links per host, no notification burst for a new account; diagnostics text with and without names; `gh` arguments with and without login, and rejected logins.
- **Previews:** the new popover states and the account list in Settings, English and German.
- **Manual checklist:** new section for two real accounts: add a second account, break its token, see the error line and the kept list, fix it, remove it.
- No test touches the real keychain, settings file, `gh` or network.

## Documentation

- ADR 0021: several accounts, with the decisions above and what it changes in ADR 0014 and 0015.
- `docs/SPEC.md`: scenarios, F1 (scope per account), auth, settings file, diagnostics.
- `AGENTS.md`: layout table where it names single-account pieces.
- `docs/TROUBLESHOOTING.md`: one account fails; two accounts on one host and `gh`.
- README: one line on several accounts.

## Left to the builder

- Names of types and files, as long as the split between core and app above holds.
- The exact layout of the account list in Settings and of the error line, within the existing visual language.
- Whether `AccountRefresh` is an enum with a static function or a small actor.
- The order of the work. A sensible cut: core types and tests; settings and migration; token store and CLI; cache; model; views; diagnostics; documents.

## Calls made by the author, not decided by the owner

Each of these can be changed before the plan is written.

1. The login is an optional field of the account and is what tells two accounts on one host apart. Underscores are allowed in it.
2. The existing account gets the fixed id `primary`; the settings file is migrated on start with a backup, as the store does today.
3. A token is bound to the platform and host it was entered for; editing the host means entering the token again. The old keychain entry is read only by the account `primary`, copied on first read, and deleted when the owner removes the token or that account.
4. (Decided by the owner, see above: fresh before old, approved by any account.) With equal fetch times the earlier account's copy is shown; approval by one account outweighs changes requested by another.
5. The schedule is stretched only when every account is low on budget.
6. The first list of a newly added account does not notify.
7. Group headings show the host only when the repository name is ambiguous.
8. Logs name accounts by position, never by host or login.
9. `--mock` keeps one account.
10. The ignore list stays global and matches `owner/name` without a host: ignoring a repository hides a repository of the same name on every host. Host-qualified entries would be a per-account ignore list, which is a non-goal.
