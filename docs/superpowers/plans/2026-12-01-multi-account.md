# Several Accounts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The app holds any number of accounts at once (GitHub only in this delivery) and shows one list and one counter over all of them, with a failed account keeping its last list.

**Architecture:** `MaintenanceCore` gets the per-account refresh (`AccountRefresh`), the merge for display (`AccountsOverview`) and a multi-account `RefreshPolicy`; all rules are tested with `swift test`. The app replaces its single account by an account list in the settings, keys keychain and cache by account, and the list model holds one `AccountState` per account. Views only display.

**Tech Stack:** Swift 6 (strict concurrency), Swift Testing, SwiftUI, XcodeGen, Security framework. No new dependency.

**Spec:** `docs/superpowers/specs/2026-12-01-multi-account-design.md`. Read it first; this plan does not repeat its reasoning.

## Global Constraints

- Read `AGENTS.md` before the first task. Its hard boundaries apply to every task.
- The app never writes to a hosting platform. The only process it starts is `gh auth token`.
- `MaintenanceCore` imports Foundation only and must build and pass `swift test` on Linux.
- No business logic in `App/Sources`; views contain no logic.
- Tokens never reach logs, error messages, `settings.json` or the UI. The log records `LogEvent` cases only; never host or login.
- Every text the app shows has a key in `L10n` with an English and a German wording.
- Every UI state has a SwiftUI preview backed by the mock adapter.
- No test touches the network, the real keychain, the settings file, login items, the notification centre or `gh`.
- Test-first: write the test, see it fail, then implement.
- Warnings are errors in the app build. Run `swift format format --in-place --recursive App AppTests Packages` before each commit. SwiftLint limits: line 120, function body 50, type body 250.
- Conventional Commits, small commits, no `Co-Authored-By` trailer. Never push, never tag.
- After adding a file under `App` or `AppTests`: `xcodegen generate`.
- Commands:
  - Package tests: `swift test --package-path Packages/MaintenanceCore`
  - App tests: `xcodebuild -project MaintenanceWatcher.xcodeproj -scheme MaintenanceWatcher -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData test` (without `-quiet`: it hides failing tests)
  - Everything: `scripts/check.sh` — expected last line `All checks passed.`
  - Linux, after every task that touches `Packages`: `docker run --rm -v "$PWD":/src:ro swift:6.3-noble bash -c 'cp -r /src/Packages /tmp/P && rm -rf /tmp/P/MaintenanceCore/.build && cd /tmp/P/MaintenanceCore && swift test 2>&1 | grep -E "error:|✘|Test run with"'` — expected: only `✔ Test run with …` lines. (A closure that captures a non-`Sendable` value compiles on macOS and fails on Linux; this already broke CI once.)

## Review Focus

1. **A hand-edited `settings.json`**: `accounts` empty, two entries with the same `id`, an entry with an unknown `platform`, or one without `id`. Expected: the app starts; an empty list gives the default account; the later of two equal ids is dropped; an unknown platform stays in the file but is not used; a missing id drops that entry. → Task 4.
2. **An account is removed or edited while a refresh is in flight.** Expected: the finished pass must not bring the removed account's list back, and must not store a list fetched for the old host under the edited account. → Task 7.
3. **Hosts and logins that differ only in case** (`GitHub.com` and `github.com`). Expected: treated as the same for the duplicate check, the token binding, link opening and the legacy keychain fallback. → Tasks 4, 5, 7.
4. **A login that would be read as an option** (`-u`, `--hostname=x`, empty after trimming, with a space). Expected: never passed to `gh`; the CLI is treated as not logged in. → Task 5.
5. **Clocks**: two accounts with the same `fetchedAt`, or a cached `fetchedAt` in the future. Expected: the merge is deterministic (earlier account wins a tie), and nothing crashes or loops. → Task 2.

---

### Task 1: Per-account refresh in the core

**Files:**
- Create: `Packages/MaintenanceCore/Sources/MaintenanceCore/Model/AccountID.swift`
- Create: `Packages/MaintenanceCore/Sources/MaintenanceCore/Logic/AccountRefresh.swift`
- Test: `Packages/MaintenanceCore/Tests/MaintenanceCoreTests/AccountRefreshTests.swift`

**Interfaces:**
- Consumes: `PlatformAdapter`, `RateLimitReporting`, `Scope`, `AdapterError`, `UpdatePullRequest`, `MockAdapter` (existing).
- Produces:

```swift
public struct AccountID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String
    public init(_ rawValue: String)
    public static let primary = AccountID("primary")
    // Codable as a plain JSON string (singleValueContainer), so it can be a dictionary key in files.
}

public struct AccountSource: Sendable {
    public let id: AccountID
    public let adapter: any PlatformAdapter
    public let scope: Scope
    public init(id: AccountID, adapter: any PlatformAdapter, scope: Scope)
}

public struct AccountState: Hashable, Codable, Sendable {
    public var pullRequests: [UpdatePullRequest]
    public var fetchedAt: Date?
    public var error: AdapterError?      // not encoded: an error does not survive a restart
    public var rateLimit: RateLimitStatus?  // not encoded
    public init(pullRequests: [UpdatePullRequest] = [], fetchedAt: Date? = nil,
                error: AdapterError? = nil, rateLimit: RateLimitStatus? = nil)
}

public enum AccountRefresh {
    public static func run(_ sources: [AccountSource], previous: [AccountID: AccountState],
                           now: @Sendable () -> Date) async -> [AccountID: AccountState]
}
```

- [ ] **Step 1: Write the failing tests** in `AccountRefreshTests.swift`, suite `"Refresh over several accounts"`. Use `MockAdapter(pullRequests:)`, `MockAdapter.failing(_:)`, `Fixtures.pullRequest`, `Fixtures.now`. For a rate limit and for a non-`AdapterError`, add small private test adapters in the test file (`struct LimitedAdapter: PlatformAdapter, RateLimitReporting`, `struct ThrowingAdapter: PlatformAdapter` that throws `CancellationError()`), and `actor CallCounter` to count calls.

| Test name | Assertions |
| --- | --- |
| `success replaces the list and the time and clears the error` | previous has list `[1]`, `fetchedAt: old`, `error: .network`; adapter returns `[2, 3]` → state numbers `[2, 3]`, `fetchedAt == now`, `error == nil` |
| `a failed account keeps its list and its time` | previous list `[1]`, `fetchedAt: old`; `.failing(.auth)` → numbers `[1]`, `fetchedAt == old`, `error == .auth` |
| `one account's failure changes nothing about another's result` | A fails with `.network`, B returns `[7]` → A as above, B fresh with `[7]` |
| `an error of another kind is never passed on` | `ThrowingAdapter` → `error == .unexpected("Unexpected error.")` |
| `a rate-limited account is not asked before its reset` | previous `error: .rateLimited(resetAt: now + 60)`; counter stays `0`; state unchanged |
| `a rate-limited account is asked again after its reset` | previous `error: .rateLimited(resetAt: now - 1)`; counter `1`; fresh list |
| `a rate limit without a reset time is asked again` | previous `error: .rateLimited(resetAt: nil)`; counter `1` |
| `an account that is gone is not in the result` | previous has A and B, sources only B → result keys `[B]` |
| `an account that never succeeded and fails contributes nothing` | no previous; fails → `pullRequests.isEmpty`, `fetchedAt == nil`, `error != nil` |
| `the rate limit is read after the attempt, failed or not` | `LimitedAdapter` failing with `.network` and reporting a status → `state.rateLimit == that status` |
| `no sources give no states` | `run([], …)` → `[:]` |
| `the state survives a JSON round trip without its error and rate limit` | encode then decode a state with error and rate limit → list and `fetchedAt` equal, `error == nil`, `rateLimit == nil` |

- [ ] **Step 2: Run** `swift test --package-path Packages/MaintenanceCore --filter AccountRefreshTests`. Expected: does not compile (`AccountRefresh` unknown).
- [ ] **Step 3: Implement** `AccountID.swift` and `AccountRefresh.swift` with the signatures above. All accounts run at the same time in a `withTaskGroup`; `now()` is read once per account after its attempt. Give `AccountState` explicit `CodingKeys` with `pullRequests = "pull_requests"` and `fetchedAt = "fetched_at"` only.
- [ ] **Step 4: Run** the filter again, then the whole package, then the Linux command from Global Constraints. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): refresh several accounts in one pass`.

---

### Task 2: Merging the accounts for display

**Files:**
- Create: `Packages/MaintenanceCore/Sources/MaintenanceCore/Logic/AccountsOverview.swift`
- Modify: `Packages/MaintenanceCore/Sources/MaintenanceCore/Logic/ChangeDetector.swift` (`detect`)
- Modify: `Packages/MaintenanceCore/Sources/MaintenanceCore/Model/UpdatePullRequest.swift` (one internal helper)
- Test: `Packages/MaintenanceCore/Tests/MaintenanceCoreTests/AccountsOverviewTests.swift`
- Test: `Packages/MaintenanceCore/Tests/MaintenanceCoreTests/ChangeDetectorTests.swift`

**Interfaces:**
- Consumes: `AccountID`, `AccountState` (Task 1).
- Produces:

```swift
public struct AccountsOverview: Hashable, Sendable {
    public struct Failure: Hashable, Sendable {
        public let account: AccountID
        public let error: AdapterError
        public let listFrom: Date?      // fetchedAt of the kept list; nil when there is none
    }
    public let pullRequests: [UpdatePullRequest]
    public let failures: [Failure]
    public let oldestFetch: Date?
    /// Pull requests of accounts that delivered their first list in this pass. They are recorded
    /// without a notification.
    public let firstSeen: Set<PullRequestID>

    /// - order: the accounts as configured; states of accounts not in `order` are ignored.
    /// - previous: the states before this pass; an account with no `fetchedAt` there and one now is "first".
    public init(order: [AccountID], states: [AccountID: AccountState],
                previous: [AccountID: AccountState] = [:])
}

// ChangeDetector: new parameter with a default, existing callers unchanged.
public static func detect(current: [UpdatePullRequest], ledger: NotificationLedger,
                          enabledKinds: Set<NotificationEvent.Kind> = …,
                          silent: Set<PullRequestID> = []) -> Result

// UpdatePullRequest (internal): func with(review: ReviewState) -> UpdatePullRequest
```

Merge rule for a `PullRequestID` that several accounts have: the copy of the account with the newest `fetchedAt` is kept; on equal times, the copy of the account earlier in `order`. The kept copy's `review` becomes `.approved` when any copy's `review` is `.approved`. Its position in `pullRequests` is that of its first appearance in account order.

- [ ] **Step 1: Write the failing tests.**

`AccountsOverviewTests`, suite `"Several accounts in one list"`:

| Test name | Assertions |
| --- | --- |
| `the lists follow the order of the accounts` | A `[1, 2]`, B `[3]` in repository `infra`; `order: [B, A]` → numbers `[3, 1, 2]` |
| `a state of an account that is not configured is ignored` | states A, B; `order: [A]` → only A's |
| `a pull request seen by two accounts appears once, the fresher copy` | same id; A `fetchedAt: t`, `ci: .passing`; B `fetchedAt: t + 60`, `ci: .failing` → one entry, `ci == .failing` |
| `with equal times the earlier account's copy is shown` | both `fetchedAt: t` → A's `ci` |
| `a copy without a time loses against one with a time` | A `fetchedAt: nil`, B `fetchedAt: t` → B's |
| `a time in the future does not break the merge` | A `fetchedAt: now + 1 year` → one entry, A's copy, no crash |
| `approved by any account counts as approved` | shown copy `review: .changesRequested`, other copy `.approved` → `review == .approved`; and `ReviewCounter.count(overview.pullRequests) == 0` |
| `failures are listed in account order with the time of the kept list` | A fails with kept list at `t`, B fine, C fails with none → `[Failure(A, …, t), Failure(C, …, nil)]` |
| `the oldest fetch is the stalest list on screen` | A at `t - 600`, B at `t`, C without a time → `t - 600`; no account with a time → `nil` |
| `the first list of an account is marked` | previous: A has `fetchedAt`, B has none; states: both have → `firstSeen` == ids of B's pull requests only |
| `an account that keeps failing marks nothing` | B has no `fetchedAt` before and after → `firstSeen.isEmpty` |

`ChangeDetectorTests`, add:

| Test name | Assertions |
| --- | --- |
| `a silent pull request is recorded without a notification` | primed ledger; current has a new security update with its id in `silent` → `events.isEmpty`; a second `detect` with the returned ledger, same list, `silent: []` → still no events |
| `a silent pull request still notifies when it changes later` | first call silent with `ci: .passing`; second call `ci: .failing`, not silent → one `.ciFailed` event |

- [ ] **Step 2: Run** `swift test --package-path Packages/MaintenanceCore --filter "AccountsOverviewTests|ChangeDetectorTests"`. Expected: compile failure.
- [ ] **Step 3: Implement.** In `detect`, a silent pull request gets its ledger entry exactly as today and skips the event part (the same `continue` that an unprimed ledger takes).
- [ ] **Step 4: Run** package tests and the Linux command. Expected: pass.
- [ ] **Step 5: Commit** `feat(core): merge the lists of several accounts`.

---

### Task 3: Schedule over several accounts

**Files:**
- Modify: `Packages/MaintenanceCore/Sources/MaintenanceCore/Logic/RefreshPolicy.swift`
- Test: `Packages/MaintenanceCore/Tests/MaintenanceCoreTests/RefreshPolicyTests.swift`

**Interfaces:**
- Consumes: `AccountState`.
- Produces (the single-account functions stay and are used by the new ones):

```swift
public static func delay(interval configured: TimeInterval, accounts: [AccountState], now: Date) -> TimeInterval
public static func isStretched(interval configured: TimeInterval, accounts: [AccountState], now: Date) -> Bool
```

Rule: an account is *skipped* when its error is `.rateLimited(resetAt:)` with a reset after `now`; all others are *asked*. With no account at all, or none asked and none skipped: the interval. Otherwise the delay is the **smallest** per-account delay among the asked accounts (each computed with the existing single-account `delay`, so a low budget stretches only when every asked account is low), and never longer than the earliest reset of a skipped account plus `margin`, but never shorter than the interval; when no account is asked, it is that earliest reset plus `margin`, at least the interval.

- [ ] **Step 1: Write the failing tests** (interval 300 s, `margin` 5 s):

| Test name | Assertions |
| --- | --- |
| `without accounts the interval applies` | `delay(accounts: [])` == 300 |
| `one account low on budget does not slow down the others` | A low until `now + 800`, B healthy → 300 |
| `when every account is low the schedule is stretched` | A low until `now + 800`, B low until `now + 400` → 405; `isStretched` true |
| `a skipped account ends the wait at its reset` | A `.rateLimited(now + 100)`, B low until `now + 800` (single delay 805) → 300 (never below the interval), and with A at `now + 400` → 405 |
| `when every account is rate-limited the next pass waits for the earliest reset` | A `now + 900`, B `now + 400` → 405 |
| `an error that is not about the rate limit changes nothing` | A `.network` → 300 |

- [ ] **Step 2: Run** `--filter RefreshPolicyTests`. Expected: compile failure.
- [ ] **Step 3: Implement** the two functions.
- [ ] **Step 4: Run** package tests and the Linux command. Expected: pass.
- [ ] **Step 5: Commit** `feat(core): schedule the refresh over several accounts`.

---

### Task 4: Account list in the settings, with migration

**Files:**
- Modify: `App/Sources/Settings/AppSettings.swift`
- Modify: `App/Sources/Settings/SettingsStore.swift`
- Modify: call sites of `settings.account`, `settings.scope.excludedOwners/extraRepositories/includeForks/includeArchived` and `settings.adapterScope` in `App/Sources` and `AppTests` (use the shim below)
- Test: `AppTests/SettingsStoreTests.swift`, new `AppTests/AccountSettingsTests.swift`

**Interfaces:**
- Consumes: `AccountID`, `Platform`, `Scope`, `RepositoryRef`.
- Produces:

```swift
extension AppSettings {
    static let currentSchemaVersion = 2

    struct Account: Codable, Equatable, Identifiable {
        var id: AccountID                       // "id"
        var platform: String = "github"         // "platform"; kept as written
        var host = "github.com"                 // "host"
        var login = ""                          // "login"
        var credentialSource = CredentialSource.automatic   // "credential_source"
        var ghPath = ""                         // "gh_path"
        var scope = FetchScope()                // "scope"

        /// The platform when this version knows it; nil keeps the entry in the file but unused.
        var knownPlatform: Platform? { get }
        /// `host`, with the login in brackets when it is set: "github.com (work)".
        var displayName: String { get }
        /// What makes two accounts the same: platform, host and login, without case.
        var identity: String { get }
        /// The scope a refresh of this account uses (what `adapterScope` was).
        var adapterScope: Scope { get }
        static let `default` = Account(id: .primary)
    }

    struct FetchScope: Codable, Equatable {
        var excludedOwners: [String] = []       // "excluded_owners"
        var extraRepositories: [String] = []    // "extra_repositories"
        var includeForks = false                // "include_forks"
        var includeArchived = false             // "include_archived"
    }

    var accounts: [Account]                     // never empty
    /// Accounts this version can use: known platform, in order.
    var usableAccounts: [Account] { get }
    /// False when another account already has this identity.
    func canAdd(_ account: Account) -> Bool
    /// TRANSITIONAL, removed in Task 11: the first account, for call sites not yet converted.
    var primaryAccount: Account { get set }
}
```

`ScopeSettings` keeps only `ignoredRepositories` and `ignoredPackages`. Decoding rules: when the file has an `accounts` key, the old `account` and the old fetch keys in `scope` are ignored. When it has none, one account is built from them with id `primary` and an empty login. Entries without an `id` are dropped; of two entries with the same `id`, or the same `identity`, the later is dropped; an empty result gives `[.default]`. `SettingsStore.save` removes the top-level `account` key and the four moved keys inside `scope` from the merged object, so they do not survive as "unknown keys". `SettingsStore.migrate` is unchanged in what it does (backup `settings.backup-v1.json`, then save); only its comment changes.

- [ ] **Step 1: Write the failing tests.**

`AccountSettingsTests`, suite `"Settings: accounts"`:

| Test name | Assertions |
| --- | --- |
| `a version 1 file becomes one account named primary` | decode `{"schema_version":1,"account":{"host":"ghe.example.com","credential_source":"token","gh_path":"/x/gh"},"scope":{"excluded_owners":["acme"],"extra_repositories":["a/b"],"include_forks":true,"ignored_packages":["left-pad"]}}` → one account: `id == .primary`, host, source `.token`, `ghPath`, `login == ""`, scope fields carried over; `settings.scope.ignoredPackages == ["left-pad"]` |
| `an empty file gives the default account` | decode `{}` → `accounts == [.default]` |
| `an empty account list gives the default account` | `{"accounts":[]}` → `[.default]` |
| `an entry without an id is dropped` | two entries, one without `id` → one account |
| `of two entries with the same id the later is dropped` | → first one's host |
| `of two entries with the same platform, host and login the later is dropped, whatever the case` | `github.com`/`Work` and `GitHub.com`/`work` → one |
| `an unknown platform stays in the file but is not used` | `platform: "gitea"` → `accounts.count == 2`, `usableAccounts.count == 1`; encode → the entry is still there with `"gitea"` |
| `when accounts exist the old account key is ignored` | file with both → only `accounts` used |
| `canAdd refuses a duplicate and accepts another login on the same host` | as named |
| `the display name shows the login only when it is set` | `"github.com"`, `"github.com (work)"` |
| `the settings survive a JSON round trip` | encode/decode two accounts with every field set → equal |
| `the adapter scope of an account builds its extra repositories on its own host` | host `ghe.example.com`, extra `a/b` → `RepositoryRef.host == "ghe.example.com"`, `webURL == https://ghe.example.com/a/b`; entry `"nonsense"` left out |

`SettingsStoreTests`, add:

| Test name | Assertions |
| --- | --- |
| `a version 1 file is migrated on load after a backup` | write the version 1 file above; `load()`; backup file `settings.backup-v1.json` equals the original bytes; the file on disk has `schema_version == 2`, an `accounts` array with id `primary`, **no** `account` key, and `scope` holds only the ignore keys plus any unknown key |
| `unknown keys survive the migration` | version 1 file with top-level `"future": 1` and `"scope": {"x": 2}` → both still there |
| `a version 3 file is left untouched and reported` | `problem == .newerVersion(3)`, bytes unchanged |
| `loading twice gives the same account id` | two `load()` calls on a migrated file and on a missing file → `.primary` both times |

- [ ] **Step 2: Run** the app tests. Expected: compile failure.
- [ ] **Step 3: Implement** the settings types, decoding and the store change. Convert every existing call site mechanically to `primaryAccount` (`settings.account.host` → `settings.primaryAccount.host`, `settings.adapterScope` → `settings.primaryAccount.adapterScope`, the scope switches in `SettingsSections.swift` and `AppController.setOwner` → `primaryAccount.scope`). No behaviour changes in this task besides the file format.
- [ ] **Step 4: Run** the app tests, then `scripts/check.sh`. Expected: `All checks passed.`
- [ ] **Step 5: Commit** `feat(app): keep a list of accounts in the settings`.

---

### Task 5: Credentials per account

**Files:**
- Modify: `App/Sources/Services/TokenStore.swift`, `App/Sources/GitHubCLI.swift`
- Modify: call sites in `App/Sources/AppController.swift`, `App/Sources/Services/Diagnostics.swift`, `App/Sources/MaintenanceWatcherApp.swift`, `App/Sources/Previews/PreviewSupport.swift`, `AppTests/TestSupport.swift`
- Test: `AppTests/CredentialTests.swift`, `AppTests/GitHubCLITests.swift`

**Interfaces:**
- Consumes: `AppSettings.Account` (Task 4).
- Produces:

```swift
/// What a token belongs to. A token is handed out only for the platform and host it was saved for.
struct TokenKey: Hashable, Sendable {
    var account: AccountID
    var platform: String
    var host: String            // compared without case
    init(_ account: AppSettings.Account)
}

protocol TokenStoring: Sendable {
    func token(for key: TokenKey) -> String?
    func hasToken(for key: TokenKey) -> Bool
    @discardableResult func save(_ token: String, for key: TokenKey) -> Bool
    /// Removes every token of the account, whatever host it was saved for.
    @discardableResult func delete(account: AccountID) -> Bool
}

struct GitHubCLI {
    func token(host: String, login: String = "") async throws -> String
    static func isValidLogin(_ login: String) -> Bool
    /// The arguments for `gh`, or nil when host or login must not become an argument.
    static func arguments(host: String, login: String) -> [String]?
}

struct CredentialResolver {
    var account: AppSettings.Account
    var cli: GitHubCLI
    var store: any TokenStoring
    func resolve() async throws -> (token: String, origin: Origin)
    func token() async throws -> String
}
```

Keychain layout (`KeychainTokenStore`): service unchanged (`info.rinne.maintenance-watcher.token`); `kSecAttrAccount` is `"<id>|<platform>|<host lowercased>"`. `save` first deletes every item of the service whose account attribute starts with `"<id>|"`. Legacy rule: only for `key.account == .primary`, when no new item exists and an item with `kSecAttrAccount == host.lowercased()` (the old layout) exists, `token(for:)` returns it and copies it to the new layout; `hasToken` counts it; `delete(account: .primary)` also deletes every item of the service whose account attribute contains no `|`. Put the layout rules into a pure, testable type `TokenLayout` (static functions `attribute(for:)`, `belongs(_:to:)`, `isLegacy(_:)`) and add an in-memory `MemoryTokenStore: TokenStoring` in `AppTests/TestSupport.swift` that follows the same rules through `TokenLayout`, including a way to seed a legacy entry. The real keychain is not tested.

`isValidLogin`: not empty, at most 100 characters, first character an ASCII letter or digit, the rest ASCII letters, digits, `-` or `_`. `arguments`: `["auth", "token", "--hostname", host]`, plus `["--user", login]` when the trimmed login is not empty; `nil` when the host is invalid or a non-empty login is invalid.

- [ ] **Step 1: Write the failing tests.**

`GitHubCLITests`, add:

| Test name | Assertions |
| --- | --- |
| `without a login gh is asked for the host's active account` | `arguments(host: "github.com", login: "")` == `["auth","token","--hostname","github.com"]`; same for `"  "` |
| `with a login gh is asked for that account` | `login: "octo_corp"` → `[…, "--user", "octo_corp"]` |
| `a login that could be read as an option is never passed on` (arguments: `"-u"`, `"--hostname=x"`, `"a b"`, `"a;b"`, `"_a"`, 101 × `"a"`) | `arguments` == `nil`; `isValidLogin` false |
| `logins of managed accounts are valid` (arguments: `"octo-cat"`, `"octo_corp"`, `"0x"`) | true |
| `an invalid login is treated as not logged in` | `await token(host: "github.com", login: "-u")` throws `AdapterError.auth` (use a `GitHubCLI` whose `locations` point at `/usr/bin/true`; the process must not be reached — assert by the thrown error) |

`CredentialTests`, add (with `MemoryTokenStore`):

| Test name | Assertions |
| --- | --- |
| `a token is handed out only for the host it was saved for` | save for account A on `github.com`; key of A with host `evil.example.com` → `nil`, `hasToken` false; with `GitHub.com` → the token |
| `saving for a new host forgets the token of the old one` | save on host 1, save on host 2, key with host 1 → `nil` |
| `two accounts on one host have their own tokens` | A and B on `github.com` → different tokens; deleting A leaves B |
| `the primary account finds the old entry and takes it over` | seed legacy entry `github.com`; primary key on `github.com` → token; afterwards the new layout holds it |
| `only the primary account reads the old entry` | another account id on `github.com` → `nil` |
| `the old entry is not used for another host` | primary key with host `ghe.example.com`, legacy entry `github.com` → `nil` |
| `removing the primary account's token removes the old entry too` | after `delete(account: .primary)`: primary key → `nil`, and a new account on that host → `nil` |
| `the resolver asks the CLI for the account's login` | resolver with `source: .token` never uses the CLI; with a stored token → origin `.ownToken` |

- [ ] **Step 2: Run** the app tests. Expected: compile failure.
- [ ] **Step 3: Implement.** Convert call sites: the controller builds a resolver per account (still only for `primaryAccount` until Task 7); `hasToken`, `saveToken`, `removeToken` use `TokenKey(settings.primaryAccount)`.
- [ ] **Step 4: Run** `scripts/check.sh` (it includes `scripts/check-read-only.sh`, which must still find `gh auth token` as the only process). Expected: `All checks passed.`
- [ ] **Step 5: Commit** `feat(app): keep credentials per account`.

---

### Task 6: Cache per account

**Files:**
- Modify: `App/Sources/ListCache.swift`, `App/Sources/Previews/PreviewSupport.swift` (`PreviewCache`), `App/Sources/PullRequestListModel.swift` (two call sites)
- Test: `AppTests/ListCacheTests.swift`

**Interfaces:**
- Consumes: `AccountID`, `AccountState` (Task 1).
- Produces:

```swift
struct CachedList: Codable, Equatable {
    static let currentSchemaVersion = 2
    var schemaVersion: Int                      // "schema_version"
    var accounts: [AccountID: AccountState]     // "accounts": object keyed by the id's string
}

protocol ListCaching: Sendable {
    func load() -> [AccountID: AccountState]
    func save(_ states: [AccountID: AccountState])
}
```

A version 1 file (`saved_at`, `pull_requests`) is read as `[.primary: AccountState(pullRequests:, fetchedAt: saved_at)]` and is **not** deleted. Encode `accounts` as a JSON object keyed by `rawValue` (encode through `[String: AccountState]`; a `[AccountID: …]` dictionary would otherwise encode as an array). The existing rules stay: a corrupt file is removed, a file from a newer version is left untouched and neither read nor overwritten.

- [ ] **Step 1: Write the failing tests** in `ListCacheTests`:

| Test name | Assertions |
| --- | --- |
| `the lists of two accounts survive a round trip with their own times` | save two states, load → equal lists and `fetchedAt`; errors and rate limits are gone |
| `a version 1 cache is read as the list of the primary account` | write `{"schema_version":1,"saved_at":"2026-11-30T09:14:00Z","pull_requests":[…]}` → `[.primary]` with that time |
| `the cache file holds an object keyed by account id` | saved JSON: `accounts` is a dictionary with key `"primary"` |
| `a cache from a newer version is neither read nor overwritten` | version 3 file → `load()` empty; after `save`, bytes unchanged |
| `a corrupt cache is discarded` | unchanged behaviour |

- [ ] **Step 2: Run.** Expected: compile failure.
- [ ] **Step 3: Implement.** In the model, load `cache.load()[.primary]` and save `[.primary: …]` for now; Task 7 replaces both.
- [ ] **Step 4: Run** `scripts/check.sh`. Expected: `All checks passed.`
- [ ] **Step 5: Commit** `feat(app): cache the list of each account`.

---

### Task 7: List model and controller over several accounts

**Files:**
- Modify: `App/Sources/PullRequestListModel.swift`, `App/Sources/AppController.swift`, `App/Sources/MaintenanceWatcherApp.swift`, `App/Sources/Previews/PreviewSupport.swift`, `App/Sources/Services/FileLogger.swift`, `App/Sources/Views/PopoverView.swift` (only what no longer compiles: `model.error`), `App/Sources/StatusItemController.swift` (if it reads `model.error`)
- Test: `AppTests/PullRequestListModelTests.swift`, new `AppTests/AccountListModelTests.swift`, `AppTests/AppControllerTests.swift`, `AppTests/TestSupport.swift`

**Interfaces:**
- Consumes: Tasks 1–6.
- Produces:

```swift
// PullRequestListModel
struct ConfiguredAccount: Sendable {            // what the model needs to know about an account
    var id: AccountID
    var host: String
    var displayName: String
    var source: AccountSource
}
init(accounts: [ConfiguredAccount], isMock: Bool = false, cache: …, links: …, ledgerStore: …,
     notifier: …, logger: …, now: …)
/// Convenience for tests and previews: one account named `.primary` on github.com.
convenience init(adapter: any PlatformAdapter, isMock: Bool = false, host: String = "github.com",
                 scope: Scope = .default, cache: …, …)
private(set) var accounts: [ConfiguredAccount]
private(set) var states: [AccountID: AccountState]
private(set) var failures: [AccountsOverview.Failure]
var error: AdapterError? { failures.first?.error }     // kept for the views until Task 8
func reconfigure(accounts: [ConfiguredAccount])
func displayName(of account: AccountID) -> String?

// AppController.Dependencies
var makeAdapter: @MainActor (AppSettings.Account, AppSettings, CredentialResolver) -> any PlatformAdapter

// LogEvent: `.refreshFailed(AdapterError)` becomes `.refreshFailed(account: Int, AdapterError)`,
// `.rateLimitLow(remaining:)` becomes `.rateLimitLow(account: Int, remaining: Int)`; the account is its
// 1-based position, printed as `account=2`.
```

Behaviour:
- `refresh()` snapshots `accounts` at its start, calls `AccountRefresh.run`, and then keeps a result only for an account that is still configured **with the same id, host and adapter scope** as in the snapshot; for any other account the state from before the pass stays (Review Focus 2).
- `reconfigure(accounts:)` drops the state of every account that is gone and of every account whose `host` changed.
- After a pass: `AccountsOverview(order:states:previous:)` → `pullRequests`, `failures`, `lastRefresh = oldestFetch`; `present()`; `cache.save(states)`; `ChangeDetector.detect(…, silent: overview.firstSeen)`. Notifications run when at least one account succeeded in this pass.
- `status` is `.error` when `failures` is not empty.
- `nextRefreshDelay` / `isScheduleStretched` use the Task 3 functions with the states in account order.
- Links: `open(_ pullRequest:)`, `copyLink(of:)`, `open(_ url:)` and the notification filter allow a URL when `LinkPolicy.allows(url, host:)` holds for the host of **any** configured account. A pull request's own `repository.host` must also be one of them.
- The controller builds one `ConfiguredAccount` per `settings.usableAccounts` entry (resolver and adapter per account) and calls `model.reconfigure` when accounts, agent rules change. `hasToken`, `saveToken(_:for:)`, `removeToken(for:)`, `testConnection(for:)`, `loadOwners(for:)`, `setOwner(_:included:for:)` take an `AccountID`; `connection` and `owners` become dictionaries keyed by it. Add `selectedAccount: AccountID` (defaults to the first account) so the existing Settings section keeps working on one account until Task 9.

- [ ] **Step 1: Write the failing tests.** Add to `TestSupport.swift` a helper `account(_ id: String, host: String = "github.com", adapter:) -> ConfiguredAccount` and a `SwitchableAdapter` (an actor-backed adapter whose result can be changed and which can suspend until released, for the in-flight tests).

`AccountListModelTests`, suite `"Pull request list model: several accounts"`:

| Test name | Assertions |
| --- | --- |
| `the lists of all accounts make one list and one counter` | A: mock list, B: two pull requests on `ghe.example.com` → `totalCount` == sum, `counter` == `MockData.needsReviewCount + 2` |
| `a failed account keeps its list and is named` | refresh; B fails next → B's rows still in `visibleRows`; `failures.map(\.account) == [B]`; `status == .error`; `failures[0].listFrom` == time of the first pass |
| `the other account is fresh while one fails` | A's list changes in the second pass → shown |
| `a failed account does not notify again when it comes back` | pass 1 ok, pass 2 B fails, pass 3 B ok with the same list → notifier got nothing after pass 1 |
| `the first list of an added account does not notify` | primed ledger; `reconfigure` adds B with a security update → no notification; a later new security update in B notifies |
| `a removed account's list is gone at once` | `reconfigure(accounts: [A])` → B's rows gone before any refresh |
| `an account removed during a refresh does not come back` | B suspended in flight; `reconfigure(accounts: [A])`; release → no rows of B, no state for B |
| `a list fetched for the old host is not kept after the host changed` | B in flight on host 1; `reconfigure` with B on host 2; release → B has no rows |
| `a link is opened only on the host of a configured account` | pull request on B's host opens; one on `evil.example.com` does not; `GHE.example.com` in the settings matches `ghe.example.com` in the link |
| `the cache holds every account and is read back per account` | after refresh `cache.saved` has both ids; a new model with that cache shows both lists before any refresh |
| `the schedule is stretched only when every account is low` | via `isScheduleStretched` with two `LimitedAdapter`-style mocks |
| `the oldest list sets the age in the header` | A fresh, B kept from earlier → `lastRefresh` == B's time |

`AppControllerTests`, add: `two accounts in the settings give two sources`, `an account with an unknown platform is not used`, `changing one account's host drops only that account's list`, `a token is saved for the chosen account only`.

Existing model tests keep passing through the convenience initialiser.

- [ ] **Step 2: Run** the app tests. Expected: compile failure.
- [ ] **Step 3: Implement.** Keep the model free of decisions: it calls the core types and stores what they return.
- [ ] **Step 4: Run** `scripts/check.sh`. Expected: `All checks passed.`
- [ ] **Step 5: Commit** `feat(app): refresh and show several accounts`.

---

### Task 8: Popover: one line per failed account, and hosts on ambiguous groups

**Files:**
- Modify: `App/Sources/Views/PopoverView.swift`, `App/Sources/Views/DisplayText.swift`, `App/Sources/Localization/L10n.swift`, `App/Resources/en.lproj/*`, `App/Resources/de.lproj/*`, `App/Sources/Previews/PreviewSupport.swift`, `Packages/MaintenanceCore/Sources/MaintenanceCore/Logic/RepositoryGroup.swift`, `Packages/MaintenanceCore/Sources/MaintenanceCore/Mock/MockData.swift`
- Test: `Packages/MaintenanceCore/Tests/MaintenanceCoreTests/RepositoryGroupTests.swift`, `Packages/MaintenanceCore/Tests/MaintenanceCoreTests/MockAdapterTests.swift`, `AppTests/DisplayTextTests.swift`, `AppTests/LocalizationTests.swift`

**Interfaces:**
- Consumes: `AccountsOverview.Failure`, `model.failures`, `model.displayName(of:)`.
- Produces:

```swift
// Core
extension RepositoryGroup {
    /// The repositories whose `owner/name` occurs on more than one host among these groups.
    public static func ambiguous(_ groups: [RepositoryGroup]) -> Set<RepositoryRef>
}
extension MockData {
    /// A second mock account: two pull requests in `acme/storefront` on `ghe.example.com`.
    public static func secondAccount(now: Date) -> [UpdatePullRequest]
}
// App
extension AccountsOverview.Failure {
    /// "github.example.com (work): not reachable – list from 09:14", or "… – no list yet".
    func line(name: String, strings: Strings, now: Date) -> String
}
```

New `L10n` keys (English / German): `accountFailureListFrom` ("%@: %@ – list from %@" / "%@: %@ – Liste von %@"), `accountFailureNoList` ("%@: %@ – no list yet" / "%@: %@ – noch keine Liste"). The middle part is the existing `AdapterError.message`. The time is the clock time for a list from today, otherwise the existing `RefreshAge` wording.

- [ ] **Step 1: Write the failing tests.**
  - `RepositoryGroupTests`: `a repository name on two hosts is ambiguous` (`acme/storefront` on `github.com` and `ghe.example.com` → both refs in the set; `Acme/Storefront` counts as the same name) and `one host gives no ambiguity`.
  - `MockAdapterTests`: `the second account shares a repository name with the first, on another host`.
  - `DisplayTextTests`: `the failure line names the account, the error and the time of its list` (English and German, with and without a kept list).
  - `LocalizationTests` already checks that every key has both wordings; it must pass with the new keys.
- [ ] **Step 2: Run** package and app tests. Expected: failures.
- [ ] **Step 3: Implement.** In `PopoverView`, replace the single error line by one `noteLine` per `model.failures` entry (same symbol, `Text(verbatim:)`). A group heading shows `host/owner/name` when its repository is in `RepositoryGroup.ambiguous(model.groups)`, otherwise as today. Extend `PreviewHost` with `init(accounts: [(name: String, host: String, adapter: MockAdapter)], …)` and add previews to `PopoverView.swift`: `"Two accounts"`, `"Two accounts, one failed, list kept"` (second account `.failing(.network)` with a `PreviewCache` that holds its list), `"Two accounts, one failed, German"`, `"All accounts failed"`.
- [ ] **Step 4: Run** `scripts/check.sh` and the Linux command. Expected: pass.
- [ ] **Step 5: Commit** `feat(app): show which account failed and tell equal repository names apart`.

---

### Task 9: Account list in Settings

**Files:**
- Modify: `App/Sources/Views/SettingsSections.swift`, `App/Sources/Views/SettingsScreen.swift`, `App/Sources/AppController.swift`, `App/Sources/Localization/L10n.swift`, both `.lproj`
- Create: `App/Sources/Views/AccountsSection.swift`
- Test: `AppTests/AppControllerTests.swift`, `AppTests/LocalizationTests.swift`

**Interfaces:**
- Consumes: Task 7's controller API, `AppSettings.canAdd`.
- Produces:

```swift
// AppController
enum AccountChange: Equatable { case added(AccountID), duplicate, invalidLogin }
@discardableResult func addAccount(host: String, login: String) -> AccountChange   // platform "github"
/// Removes the account, its tokens and its list. False for the last account.
@discardableResult func removeAccount(_ id: AccountID) -> Bool
/// Applies an edit to one account; refuses one that would duplicate another account.
@discardableResult func updateAccount(_ id: AccountID, _ change: (inout AppSettings.Account) -> Void) -> AccountChange?
var canRemoveAccounts: Bool { get }       // more than one account
```

New account ids are `AccountID(UUID().uuidString.lowercased())`; inject the generator through `Dependencies` (`makeAccountID: () -> AccountID`) so tests get fixed ids. `updateAccount` with a changed platform or host drops that account's list (Task 7 does that through `reconfigure`) and leaves the token unreachable by the Task 5 binding; a changed login keeps the token.

New `L10n` keys (English / German): `accountsTitle` ("Accounts" / "Konten"), `accountAdd` ("Add account" / "Konto hinzufügen"), `accountRemove` ("Remove account" / "Konto entfernen"), `accountRemoveConfirm` ("Remove %@? Its token is deleted from the keychain." / "%@ entfernen? Der Token wird aus dem Schlüsselbund gelöscht."), `accountLogin` ("Login (optional)" / "Login (optional)"), `accountLoginHint` ("Only needed for a second account on the same host." / "Nur für ein zweites Konto auf demselben Host nötig."), `accountDuplicate` ("This account exists already." / "Dieses Konto gibt es schon."), `accountInvalidLogin` ("A login has letters, digits, hyphens and underscores only." / "Ein Login besteht nur aus Buchstaben, Ziffern, Bindestrichen und Unterstrichen."), `accountTokenNeeded` ("The host changed: enter the token again." / "Der Host wurde geändert: Token neu eingeben."), `accountUnknownPlatform` ("This version cannot use this account." / "Diese Version kann dieses Konto nicht verwenden.").

- [ ] **Step 1: Write the failing tests** in `AppControllerTests`:

| Test name | Assertions |
| --- | --- |
| `adding an account saves it and selects it` | `.added(id)`; `settings.accounts.count == 2`; `selectedAccount == id`; returned refresh flag true |
| `a duplicate account is refused, whatever the case` | `.duplicate`; count unchanged |
| `an account with a login that is not one is refused` | `addAccount(host:, login: "-u")` → `.invalidLogin` |
| `a second account on the same host needs another login` | same host, login `work` → `.added` |
| `removing an account deletes its token and its list` | token store has none for it; model has no state for it; `selectedAccount` is the first account |
| `the last account cannot be removed` | `false`; `canRemoveAccounts == false` |
| `editing the host makes the token unreachable until it is entered again` | `hasToken(for: id) == false` after the edit, true before |
| `editing an account into a copy of another one is refused` | `.duplicate`; settings unchanged |

- [ ] **Step 2: Run** the app tests. Expected: compile failure.
- [ ] **Step 3: Implement** the controller methods, then `AccountsSection`: a list of accounts by `displayName` (an unusable one greyed with `accountUnknownPlatform`), add and remove below it, removal with an inline confirmation (no alert: the popover must stay open). Selecting an account shows the existing account controls (host, login, credential source, token, `gh` path, test connection, owners, extra repositories, forks, archived) bound to `selectedAccount`. Previews in `AccountsSection.swift`: `"Accounts"`, `"Accounts, German"`, `"Accounts, remove confirmation"`, `"Account with unknown platform"`.
- [ ] **Step 4: Run** `scripts/check.sh`. Expected: `All checks passed.`
- [ ] **Step 5: Commit** `feat(app): add and remove accounts in Settings`.

---

### Task 10: Diagnostics per account

**Files:**
- Modify: `App/Sources/Services/Diagnostics.swift`, `App/Sources/Views/DiagnosticsSection.swift`, `App/Sources/AppController.swift` (`runDiagnostics`), `App/Sources/Localization/L10n.swift`, both `.lproj`
- Test: `AppTests/DiagnosticsTests.swift`

**Interfaces:**
- Produces:

```swift
struct DiagnosticsReport: Equatable {
    struct AccountBlock: Equatable, Identifiable {
        var id: AccountID
        var title: String            // display name, or "Account 2" without names
        var checks: [DiagnosticCheck]
    }
    var accounts: [AccountBlock]
    var general: [DiagnosticCheck]   // settings file, updates
    func text(_ strings: Strings) -> String
}
```

`DiagnosticsRunner` keeps its checks and is run once per usable account (at the same time), with that account's resolver, adapter, scope and last error; the global checks are computed once. `tokenCanWrite` in the controller becomes true when it is true for any account. New `L10n` key `diagAccountNumbered` ("Account %d" / "Konto %d").

- [ ] **Step 1: Write the failing tests** in `DiagnosticsTests`:

| Test name | Assertions |
| --- | --- |
| `each account gets its own block, in the order of the accounts` | two accounts → two blocks; the failing account's block has the failed check, the other's passes |
| `without names the blocks are called Account 1 and Account 2` | `includeNames: false` → titles; the text contains neither host nor login |
| `with names a block is headed by host and login` | `"ghe.example.com (work)"` |
| `the global checks appear once` | settings and updates checks in `general`, not in any block |
| `the text never contains a token` | the stand-in token of the test store is absent |

- [ ] **Step 2: Run.** Expected: compile failure.
- [ ] **Step 3: Implement**; the section renders one titled group per block. Add a preview `"Diagnostics, two accounts"` to `DiagnosticsSection.swift`.
- [ ] **Step 4: Run** `scripts/check.sh`. Expected: `All checks passed.`
- [ ] **Step 5: Commit** `feat(app): run the diagnostics for every account`.

---

### Task 11: Remove the transitional pieces and write the documents

**Files:**
- Modify: `App/Sources/Settings/AppSettings.swift` (delete `primaryAccount`), any remaining user of it, `App/Sources/PullRequestListModel.swift` (delete `var error` once no view reads it)
- Create: `docs/adr/0021-several-accounts.md`; modify `docs/adr/README.md`, `docs/adr/0014-status-item-popover-and-cache.md` and `docs/adr/0015-settings-credentials-notifications.md` (one line each: "changed by ADR 0021")
- Modify: `docs/SPEC.md` (scenarios, F1, "Auth, security and privacy", the settings file, Diagnostics, milestone M7 with its three deliveries), `AGENTS.md` (layout table rows for `App/Sources`), `docs/TROUBLESHOOTING.md`, `docs/MANUAL-CHECKLIST.md`, `README.md`

- [ ] **Step 1:** Delete `primaryAccount`; fix what no longer compiles by using the account the code is about. Run `grep -rn "primaryAccount" App AppTests` → no output.
- [ ] **Step 2:** Write ADR 0021 in the form of ADR 0020 (Status, Context, Decision with the owner's decisions marked, Consequences). It must record: the id `primary`; the settings and cache schema 2 and their migration; the keychain layout and the legacy rule; the merge rule (fresh before old, approved by any account); the schedule rule; the silent first list; what is global and what is per account; that `--mock` stays one account.
- [ ] **Step 3:** Update the other documents. `MANUAL-CHECKLIST.md` gets a section "Several accounts": add a second account; both lists appear; break the second account's token → its line appears and its list stays; fix it → the line goes and nothing notifies; add a second account on the same host with a login; remove an account → its rows and its keychain entry are gone; start once with a version 1 `settings.json` → the backup exists and the token still works.
- [ ] **Step 4: Run** `scripts/check.sh` and the Linux command. Expected: `All checks passed.` and only `✔ Test run with …`.
- [ ] **Step 5: Commit** `docs: describe several accounts and record ADR 0021` (the code removal as its own commit before it: `refactor(app): remove the single-account shim`).

## After the last task

Report what was verified and how, and what was not: the previews were built but need the owner's eyes; nothing was run against a second real account; the real keychain migration is covered by the manual checklist only. Do not run `scripts/release.sh`; the owner releases.
