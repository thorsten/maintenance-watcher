# GitLab Adapter Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An account of the platform GitLab (self-hosted, 18.0 or newer, Community or Enterprise Edition) is read into the same list and counter as the GitHub accounts.

**Architecture:** A new package target `GitLabAdapter`, a sibling of `GitHubAdapter`, with its own GraphQL client, queries, response types and mapping. It fills the core's `PullRequestSnapshot`; classification, merge, cache and counter stay in the core untouched. The app learns the platform in four places: settings, credentials, the adapter factory and the account form.

**Tech Stack:** Swift 6, Foundation only in the package (builds on Linux), Swift Testing, SwiftUI in the app, GitLab GraphQL API (`POST https://<host>/api/graphql`).

**Spec:** `docs/superpowers/specs/2026-12-01-gitlab-adapter-design.md`

## Global Constraints

- The app never writes to a hosting platform. No mutation, no REST call. `PlatformAdapter` gets no write method.
- POST is set in exactly one place per adapter target, its `GraphQLClient.swift`, which sends only the documents of that target's `Queries.swift`. No network request anywhere else. `scripts/check-read-only.sh` must pass.
- The GitHub adapter's sources and behaviour do not change.
- GitLab knowledge lives in `Packages/MaintenanceCore/Sources/GitLabAdapter` only. Core and app get no GitLab API detail.
- `MaintenanceCore` and `GitLabAdapter` import Foundation only (`FoundationNetworking` behind `#if canImport`) and build and pass `swift test` on Linux.
- Tokens never reach logs, error messages, settings files or the UI. No error text contains a response body.
- Everything read from GitLab is untrusted input: plain text, `Text(verbatim:)`, links only to `https` on the account's host.
- Every field and argument used must exist in GitLab 18.0 Community Edition: defined in GitLab's public source at tag `v18.0.0-ee` outside the `ee/` directory. `approvalsLeft` is Enterprise only and is not used.
- Test-first for all package code. Fixtures, never live calls, in tests. No test touches the network, the real keychain, login items, the notification centre, the settings file or `gh`.
- Every UI state has a preview backed by the mock adapter. Views contain no logic. Every text has an `L10n` key in English and German.
- SwiftLint limits: line 120, function body 50, type body 250, file 400, identifiers 3 to 40 characters, `isEmpty` instead of `count == 0`.
- Conventional Commits, subject at most 72 characters, small commits, no `Co-Authored-By` trailer. Never push, never tag. `CHANGELOG.md` is not edited by hand.
- After every task: `scripts/check.sh` ends with `All checks passed.`; after every task that touches `Packages`, also the Linux check:
  `docker run --rm -v "$PWD":/src:ro swift:6.3-noble bash -c 'cp -r /src/Packages /tmp/P && rm -rf /tmp/P/MaintenanceCore/.build && cd /tmp/P/MaintenanceCore && swift test 2>&1 | grep -E "error:|✘|Test run with"'`
- New files in `App` or `AppTests` need `xcodegen generate` before the app tests run. App tests run without `-quiet`.

## Review Focus

1. **A redirect to another host.** The instance answers with a 3xx. Expected: the client follows no redirect, the token is never sent anywhere but to the configured host, the refresh fails with `.unexpected`. Test in Task 1.
2. **An instance that lacks a field.** GitLab answers 200 with `errors` and no `data` ("Field 'x' doesn't exist on type 'y'"). Expected: the refresh fails with `.unexpected` carrying that first message in one line, no crash, no partial list. Test in Task 1.
3. **Nulls where the schema allows them.** A merge request without author, without pipeline, with `webUrl` null, a `null` entry inside `nodes`, a project that answers `null`. Expected: the merge request is shown with empty or `none` values, or skipped and counted, never a failed refresh. Tests in Tasks 2 and 3.
4. **Paging that does not end.** GitLab repeats a cursor or reports `hasNextPage` forever. Expected: the loop ends on a repeated cursor and after a fixed number of pages. Test in Task 3.
5. **A path with more than two parts or foreign characters.** `group/sub/project` as an extra repository, in the ignore list and in the list header; `a/../b`, a path with a space or a quote. Expected: the three-part path works everywhere; the invalid ones are left out and never reach a query. Tests in Tasks 2 and 4.

---

### Task 1: Package target and GraphQL client

**Files:**
- Modify: `Packages/MaintenanceCore/Package.swift`
- Create: `Packages/MaintenanceCore/Sources/GitLabAdapter/GraphQLClient.swift`
- Create: `Packages/MaintenanceCore/Tests/GitLabAdapterTests/StubURLProtocol.swift` (a copy of the GitHub test target's stub, with its `Handover` box)
- Create: `Packages/MaintenanceCore/Tests/GitLabAdapterTests/Support.swift`, `ClientTests.swift`, `Fixtures/README.md`, `Fixtures/error-missing-field.json`, `Fixtures/error-complexity.json`
- Modify: `scripts/check-read-only.sh`

**Interfaces:**
- Consumes: `AdapterError`, from `MaintenanceCore`.
- Produces (all internal to the module unless marked):

```swift
public typealias TokenProvider = @Sendable () async throws -> String

actor GraphQLClient {
    init(host: String, tokenProvider: @escaping TokenProvider, session: URLSession,
         maxConcurrentRequests: Int = 6, now: @escaping @Sendable () -> Date)
    /// `https://<host>/api/graphql`; nil for a host that is not letters, digits, `.` and `-`.
    static func endpoint(forHost host: String) -> URL?
    private(set) var requestCount: Int
    func run<Payload: Decodable & Sendable>(
        _ query: String, variables: [String: GraphQLValue] = [:], as type: Payload.Type = Payload.self
    ) async throws -> (payload: Payload, partialErrors: [String])
}
enum GraphQLValue: Encodable, Hashable { case string(String), int(Int), strings([String]), null }
```

- [ ] **Step 1: Add the targets.** In `Package.swift`: product `.library(name: "GitLabAdapter", targets: ["GitLabAdapter"])`, target `.target(name: "GitLabAdapter", dependencies: ["MaintenanceCore"])`, test target `GitLabAdapterTests` with `resources: [.copy("Fixtures")]`.

- [ ] **Step 2: Write the failing client tests** in `ClientTests.swift` (suite "GitLab client"), with a stubbed session as the GitHub tests build one:
  - `endpoint`: `gitlab.example.com` gives `https://gitlab.example.com/api/graphql`; `host:8443`, `host/gitlab`, empty give nil.
  - A request is a POST to that endpoint with `Authorization: Bearer t0ken`, `Content-Type: application/json`, and a body with `query` and `variables`.
  - A throwing token provider and an empty token give `.auth` and send nothing.
  - Status 401 gives `.auth`; 403 gives `.auth`; 429 with `Retry-After: 30` gives `.rateLimited(resetAt: now + 30)`; 429 with `RateLimit-Reset: <epoch>` gives that time; 429 without either gives `now + 60`; after a 429 the next `run` before that time throws `.rateLimited` without sending.
  - 502, 503, 504, a connection failure and a non-HTTP response give `.network`.
  - 500 gives `.unexpected("GitLab answered with HTTP status 500.")`.
  - Review Focus 2: `error-missing-field.json` (`{"errors":[{"message":"Field 'approvalsLeft' doesn't exist on type 'MergeRequest'"}]}`) gives `.unexpected` with exactly that message; a message longer than 200 characters or with a line break is cut to its first line and 200 characters plus `…`.
  - `error-complexity.json` (`{"errors":[{"message":"Query has complexity of 312, which exceeds max complexity of 250"}]}`) gives `.unexpected("GitLab refused the query as too complex.")`.
  - Errors together with data are returned as `partialErrors`, shortened the same way.
  - A body that is not JSON gives `.unexpected("GitLab sent a response that could not be read.")`.
  - No error description contains `t0ken` or a piece of the response body other than the first GraphQL message (iterate over every failure case above).
  - Review Focus 1: the client's redirect handling returns no new request for a redirect to another host and for one to the same host (test the delegate method or the function it calls directly); a 302 answer gives `.unexpected("GitLab answered with HTTP status 302.")`.
  - With `maxConcurrentRequests: 2` and five delayed requests, never more than two are in flight (as `ConcurrencyTests` does for GitHub).

- [ ] **Step 3: Run** `swift test --package-path Packages/MaintenanceCore --filter GitLabAdapterTests`. Expected: build failure, `GraphQLClient` not found.

- [ ] **Step 4: Implement `GraphQLClient`** after the model of `Sources/GitHubAdapter/GraphQLClient.swift`, without the rate limit object, the scope header and the `RateLimited` constraint. `request.httpMethod = "POST"` appears exactly once. Redirects are never followed; the way to do that must also compile on Linux (`FoundationNetworking`).

- [ ] **Step 5: Run the filter again.** Expected: all pass.

- [ ] **Step 6: Extend `scripts/check-read-only.sh`.** A list of both client files replaces `graphql_client`; the "outside the client" checks exclude both, and each file must contain `httpMethod` exactly once. Reword the header comment ("the GraphQL clients"). Run `scripts/check-read-only.sh`. Expected: `read-only check: no write calls found.` Then put `request.httpMethod = "POST"` a second time into the new client, run it (expected: failure naming the client), and remove it again.

- [ ] **Step 7: Run `scripts/check.sh` and the Linux check.** Expected: `All checks passed.` and a passed test run.

- [ ] **Step 8: Commit.** `feat(gitlab): add the adapter target and its GraphQL client`

---

### Task 2: Queries, response types and mapping

**Files:**
- Create: `Packages/MaintenanceCore/Sources/GitLabAdapter/Queries.swift`, `Responses.swift`, `Mapping.swift`
- Create: `docs/GITLAB-QUERIES.md`
- Create: `Packages/MaintenanceCore/Tests/GitLabAdapterTests/MappingTests.swift`, `ReadOnlyTests.swift`, fixtures `current-user.json`, `projects-page-1.json`, `projects-page-2.json`, `merge-requests.json`, `notes.json`

**Interfaces:**
- Consumes: `PullRequestSnapshot`, `PullRequestComment`, `RepositoryRef`, `CIStatus`, `ReviewState`, `Mergeable` from the core.
- Produces:

```swift
enum Queries {
    static let currentUser: String        // query CurrentUser { currentUser { username name } }
    static let projects: String           // query Projects($first: Int!, $after: String): projects(membership: true, ...)
    /// The open merge requests of `count` projects in one document, aliased p0, p1, ...; variables
    /// $path0..., $first, and $after0... for the page of each.
    static func mergeRequests(count: Int) -> String
    /// The notes of merge requests of one project: variables $path, $iids, $first.
    static let notes: String
}
struct ProjectNode: Decodable, Sendable { fullPath, webUrl, archived, isFork }
struct MergeRequestNode: Decodable, Sendable { ... }      // every field of the mapping table, all optional where GitLab allows null
struct NoteNode: Decodable, Sendable { author, body, updatedAt, system }
enum Mapping {
    static func snapshot(from node: MergeRequestNode, project: ProjectNode, host: String, viewer: String)
        -> PullRequestSnapshot?
    static func ciStatus(_ status: String?) -> CIStatus
    static func reviewState(viewer: String, approvedBy: [String], reviewerStates: [String: String], approved: Bool?)
        -> ReviewState
    static func mergeable(conflicts: Bool?, detailedStatus: String?) -> Mergeable
    static func comments(from notes: [NoteNode]) -> [PullRequestComment]
    /// A full project or namespace path: parts of letters, digits, `-`, `_`, `.`, joined by `/`; no empty
    /// part, no part that is `.` or `..`, at most 255 characters.
    static func isValidPath(_ path: String) -> Bool
    /// "group/sub/project" -> (owner: "group/sub", name: "project"); nil without a slash.
    static func split(fullPath: String) -> (owner: String, name: String)?
}
```

- [ ] **Step 1: Verify the fields.** For every field and argument the queries will use, find its definition in GitLab's source at tag `v18.0.0-ee` (`https://gitlab.com/gitlab-org/gitlab/-/raw/v18.0.0-ee/<path>`, for example `app/graphql/types/merge_request_type.rb`, `app/graphql/types/project_type.rb`, `app/graphql/resolvers/projects_resolver.rb` and the concerns it includes, `app/graphql/types/notes/`, `app/graphql/types/user_merge_request_interaction_type.rb`, the enums for pipeline status, review state and detailed merge status). Already confirmed there, outside `ee/`: `MergeRequest.iid`, `title`, `description`, `webUrl`, `author`, `sourceBranch`, `labels`, `createdAt`, `updatedAt`, `draft`, `headPipeline`, `approved`, `approvedBy`, `conflicts`, `detailedMergeStatus`, `reviewers`, `sourceProjectId`, `targetProjectId`; `UserMergeRequestInteraction.reviewState`; `Project.fullPath`, `webUrl`, `archived`, `forkedFrom`, `mergeRequests`; `Query.currentUser`, `project`, `projects`. Still to confirm: the `membership` argument of `projects`, the `state` and `iids` arguments of `Project.mergeRequests`, `Note.author`, `body`, `updatedAt`, `system`, the value `REQUESTED_CHANGES` of the review state enum, the pipeline status values, and whether `Project.isForked` exists in 18.0 (if not, a fork is a project whose `forkedFrom` is not null). A field that fails is not used; if the review state fails, `reviewState` never returns `.changesRequested`. Write the result into the report file: one line per field with the source path.

- [ ] **Step 2: Measure the complexity.** Send the drafted documents, with `queryComplexity { score limit }` added, without a token to `https://gitlab.com/api/graphql` against a public project (for example `gitlab-org/gitlab-runner`). This is a read of public data during development, never part of a test. Choose the page size of merge requests and the number of projects per document so that the score stays under 200 (the limit without a token; with one it is higher). These become the defaults of `Limits` in Task 3. If no reasonable page size fits with all fields in one document, split the merge request document into a light one (fields the origin rules need: `iid`, `title`, `author`, `sourceBranch`, `labels`, project ids) and a detail one by `iids`, and say so in the report. Record the measured scores in `docs/GITLAB-QUERIES.md`.

- [ ] **Step 3: Record fixtures.** Trim the answers from Step 2 to a few merge requests and save them as the fixtures; replace nothing but what makes them small. Where no public data shows a case (approved by the viewer, changes requested, a note of an agent), write the entry by hand from the schema and list it in `Fixtures/README.md` as written, not recorded. The fixtures contain no token and no private name.

- [ ] **Step 4: Write the failing tests.**
  `ReadOnlyTests` (suite "GitLab adapter: read-only"): every document (`currentUser`, `projects`, `mergeRequests(count:)` for 1, 2 and the default, `notes`) starts with `query `, contains neither `mutation` nor `subscription` as a word, holds one operation; project paths and iids travel as variables (`mergeRequests(count: 2)` contains `project(fullPath: $path0)` and `$path1` and no `"`); `docs/GITLAB-QUERIES.md` contains every document (skipped when the file is not there, as in the GitHub test).
  `MappingTests`:
  - Each row of the spec's mapping table from `merge-requests.json`: platform `.gitLab`, owner `group/subgroup`, name `project`, number from `iid`, title, body, URL, author, branch, labels, draft, empty `commitMessages`, `hasLinkedSecurityAlert == false`.
  - `ciStatus`: `SUCCESS` passing; `FAILED` failing; `CREATED`, `WAITING_FOR_RESOURCE`, `PREPARING`, `WAITING_FOR_CALLBACK`, `PENDING`, `RUNNING`, `MANUAL`, `SCHEDULED`, `CANCELING` pending; `CANCELED`, `SKIPPED`, nil, `"SOMETHING_NEW"` none.
  - `reviewState`, in this order: viewer in `approvedBy` (case-insensitive) gives approved even with `REQUESTED_CHANGES`; viewer's reviewer state `REQUESTED_CHANGES` gives changesRequested; `approved == false` gives reviewRequired; `approved == true` or nil gives none; another user's approval does not make it approved.
  - `mergeable`: conflicts true conflicting; false clean; nil unknown; false with detailed status `CHECKING`, `UNCHECKED` or `PREPARING` unknown.
  - Review Focus 3: no author gives `author == ""`; no pipeline gives `.none`; `webUrl` nil, not `https`, or on another host returns nil; a project `webUrl` on another host returns nil; `iid` `"abc"`, `"0"`, `"-3"` returns nil; null entries inside `labels.nodes` are dropped.
  - `comments`: system notes are left out; a note without author gets `author == ""`.
  - Review Focus 5: `isValidPath` accepts `group` (a single part is a namespace), `group/project`, `group/sub/sub2/project`, `my.group/my_project-1`; it refuses the empty string, `/a`, `a/`, `a//b`, `a/../b`, `a/./b`, `a b/c`, `a"/b`, `a/b\n`, a path of 256 characters. `split(fullPath:)` gives (`group/sub`, `project`) for three parts and nil for one.

- [ ] **Step 5: Run the filter.** Expected: build failure.

- [ ] **Step 6: Implement** `Queries`, `Responses` and `Mapping`. Decoding is tolerant: a merge request entry that cannot be decoded becomes a skipped entry, not a failed page (the GitHub target's `Responses.swift` shows the pattern with a `value` wrapper).

- [ ] **Step 7: Write `docs/GITLAB-QUERIES.md`** after the model of `docs/GITHUB-QUERIES.md`: every document verbatim, what it is for, the source path that proves each field in 18.0 Community Edition, the measured complexity.

- [ ] **Step 8: Run the filter, `scripts/check.sh` and the Linux check.** Expected: all pass.

- [ ] **Step 9: Commit.** `feat(gitlab): add queries, response types and mapping`

---

### Task 3: The adapter

**Files:**
- Create: `Packages/MaintenanceCore/Sources/GitLabAdapter/GitLabAdapter.swift`, `GitLabAdapter+Requests.swift`
- Create: `Packages/MaintenanceCore/Tests/GitLabAdapterTests/GitLabAdapterTests.swift`, `AccountTests.swift`, `AgentStatusTests.swift`; extend `ReadOnlyTests.swift`

**Interfaces:**
- Consumes: Task 1's client, Task 2's queries, nodes and mapping; `PullRequestClassifier`, `OriginClassifier`, `ClassificationRules`, `Scope`, `RefreshDiagnostics` from the core.
- Produces:

```swift
public struct GitLabAdapter: PlatformAdapter, OwnerDiscovering, DiagnosticsReporting {
    public let platform: Platform = .gitLab
    public let host: String
    public struct Limits: Hashable, Sendable {
        public init(projectPageSize: Int = 100, projectsPerRequest: Int = <measured>,
                    mergeRequestPageSize: Int = <measured>, maxConcurrentRequests: Int = 6)
    }
    public init(host: String, tokenProvider: @escaping TokenProvider, rules: ClassificationRules = .default,
                session: URLSession = .shared, limits: Limits = Limits(),
                now: @escaping @Sendable () -> Date = { Date() })
    public func checkAuth() async throws -> AccountInfo
    public func discoverOwners() async throws -> [String]
    public func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest]
    public func refreshDiagnostics() async -> RefreshDiagnostics?
}
```

It does not conform to `RateLimitReporting`.

- [ ] **Step 1: Write the failing tests** with stubbed answers per query (match on the document and its variables):
  - `checkAuth` returns user name and display name; a `null` `currentUser` (GitLab's answer for a bad token over GraphQL) throws `.auth`.
  - `discoverOwners`: member projects `alice/dotfiles`, `platform/api`, `platform/tools/cli`, `zeta/app` for the user `alice` give `["alice", "platform", "zeta"]`: the user name first when it has projects, the rest sorted without case, each once.
  - A refresh with the default scope reads all pages of `projects`, then the merge requests of all member projects, `projectsPerRequest` at a time, and returns the classified updates.
  - A project reached without group membership (`other/team/project` in the member list) is read and counts under the owner `other`.
  - `excludedOwners: ["Platform"]` drops `platform/...` projects without case; `owners: ["zeta"]` reads only those.
  - Extra repositories: `RepositoryRef(owner: "group/sub", name: "project")` on the adapter's host is read even when it is no member project; one on another host, one with an invalid path, and one that is already a member project add no request. An extra repository that answers `null` is named in `partialErrors` ("group/sub/project could not be read.") and the refresh goes on.
  - Archived projects and forks are dropped unless the scope includes them.
  - A project with a second page of merge requests gets it; a merge request seen twice is kept once.
  - Review Focus 4: an answer that repeats its `endCursor` with `hasNextPage: true` ends the loop for `projects` and for merge requests; at most `maxPages` (100) pages are read.
  - Merge requests that are no dependency update are not in the result, and their notes are never asked for.
  - Notes are read only for agent merge requests whose `sourceProjectId` equals `targetProjectId`; for one from a fork, and for one with a nil `sourceProjectId`, no notes request is sent and `agent` has no status. A valid status comment of the merge request's author arrives in `agent`. A failed notes request leaves the list intact and sets `agentCommentsReadable == false`.
  - Renovate: a merge request on `renovate/lodash-4.x` by `renovate-bot` is `.renovate`; `renovate/configure` is not listed; `[SECURITY]` in its title or the label `security` sets `isSecurity`.
  - Review: with the viewer `alice`, the fixture's approved, changes-requested, review-required and plain merge requests get the four states; the viewer comes from `currentUser` of the same refresh.
  - Diagnostics after a refresh: `owners`, `requestCount`, `fetchedPullRequests` (all open merge requests read), `updatePullRequests`, `skippedPullRequests`, `agentPullRequests`, `agentStatusComments`, `agentCommentsReadable`, `partialErrors`; `securityAlertsReadable == nil`, `tokenCanWrite == nil`. `refreshDiagnostics()` is nil before the first refresh.
  - A failing merge request request fails the refresh with its `AdapterError`; no partial list is returned.
  - `ReadOnlyTests`: a full refresh sends nothing but POSTs to `https://gitlab.example.com/api/graphql` whose `query` is one of the known documents.

- [ ] **Step 2: Run the filter.** Expected: build failure.

- [ ] **Step 3: Implement the adapter.** One refresh: `currentUser`; all pages of `projects`; owners and filters; merge requests per batch of projects, further pages per project; mapping with the viewer; early drop by `OriginClassifier.origin(author:headBranch:labels:title:rules:)`; notes per project for the agent merge requests; `PullRequestClassifier.classify`; diagnostics stored in a private actor as the GitHub adapter does. Keep `GitLabAdapter.swift` and the extension under the lint limits.

- [ ] **Step 4: Run the filter, `scripts/check.sh` and the Linux check.** Expected: all pass.

- [ ] **Step 5: Commit.** `feat(gitlab): read update merge requests of member projects`

---

### Task 4: The app knows the platform

**Files:**
- Modify: `project.yml` (the app depends on the product `GitLabAdapter`), then `xcodegen generate`
- Modify: `App/Sources/Settings/AccountSettings.swift`, `App/Sources/Services/TokenStore.swift`, `App/Sources/AppController+Accounts.swift`, `App/Sources/MaintenanceWatcherApp.swift`
- Create: `App/Sources/AdapterFactory.swift`
- Test: `AppTests/AccountSettingsTests.swift`, `AppTests/CredentialTests.swift`, `AppTests/AppControllerTests+Accounts.swift`, new `AppTests/AdapterFactoryTests.swift`

**Interfaces:**
- Consumes: `GitLabAdapter.init(host:tokenProvider:rules:session:)`.
- Produces:

```swift
extension AppSettings.Account {
    var knownPlatform: Platform?            // "github" -> .gitHub, "gitlab" -> .gitLab, without case
    var usesCLI: Bool                       // true for GitHub only
    var adapterScope: Scope                 // GitHub: owner/name; GitLab: a valid path of two or more parts
}
enum AdapterFactory {
    @MainActor static func adapter(for account: AppSettings.Account, settings: AppSettings,
                                   resolver: CredentialResolver, session: URLSession) -> any PlatformAdapter
}
extension AppController {
    func addAccount(platform: Platform, host: String, login: String) -> AccountChange
}
```

`addAccount(host:login:)` stays as the GitHub form of the new function, so existing callers and tests keep working.

- [ ] **Step 1: Write the failing tests.**
  - Settings: an account with `"platform": "gitlab"` (also `"GitLab"`) has `knownPlatform == .gitLab` and is among `usableAccounts`; `"azure"` still is not. A version 2 file with a GitLab account saved by delivery 1 loads and saves unchanged.
  - Scope, Review Focus 5: a GitLab account with extra repositories `group/project`, `group/sub/project`, `single`, `a/../b`, `a b/c`, `` yields exactly the first two, with `owner` `group` and `group/sub`, and `webURL` `https://<host>/group/sub/project`. A GitHub account with `a/b/c` still leaves it out.
  - Credentials: for a GitLab account with `credentialSource == .automatic` the resolver returns the keychain token with origin `.ownToken` and the CLI is never asked (a CLI stub that records calls stays empty); without a keychain token it throws `.auth`. `TokenStore` tests: the legacy entry is not read for a GitLab key (already so; pin it).
  - Controller: `addAccount(platform: .gitLab, host: " GitLab.Example.com ", login: "")` adds an account with platform `gitlab` and host `gitlab.example.com`, credential source `.token`, and selects it; an empty host is `.invalidHost`; `host:8443` and `host/gitlab` are `.invalidHost`; a GitLab login may contain a dot (`first.last`), a GitHub login still may not; the same host as a GitHub account's is no duplicate, the same GitLab host and login is.
  - Changing `platform` of an existing account through `updateAccount` drops its list (identity changed) and `needsTokenAgain` is true when it had a token.
  - Factory: a GitHub account gives a `GitHubAdapter`, a GitLab account a `GitLabAdapter` with the account's host; both have the settings' classification rules.

- [ ] **Step 2: Run the app tests.** Expected: the new tests fail to build or fail.

- [ ] **Step 3: Implement.** `MaintenanceWatcherApp` calls the factory in `makeAdapter`. If importing both adapter modules makes `TokenProvider` ambiguous anywhere, qualify it with the module name there; do not change the GitHub target.

- [ ] **Step 4: Run `scripts/check.sh`.** Expected: `All checks passed.`

- [ ] **Step 5: Commit.** `feat(app): use GitLab accounts with a token from the keychain`

---

### Task 5: Account form, texts, mock data and previews

**Files:**
- Modify: `App/Sources/Views/AccountsSection.swift`, `App/Sources/Views/SettingsSections.swift`, `App/Sources/Localization/L10n.swift`, `App/Resources/en.lproj/Localizable.strings`, `App/Resources/de.lproj/Localizable.strings`, `App/Sources/Previews/PreviewSupport.swift`
- Modify: `Packages/MaintenanceCore/Sources/MaintenanceCore/Mock/MockData.swift`
- Test: `AppTests/LocalizationTests.swift`, `AppTests/DisplayTextTests.swift`, `Packages/MaintenanceCore/Tests/MaintenanceCoreTests/MockAdapterTests.swift`, `RepositoryGroupTests.swift`, the ignore list's and list filter's test files

**Interfaces:**
- Consumes: `addAccount(platform:host:login:)`, `usesCLI`, `knownPlatform` from Task 4.
- Produces: `MockData.gitLabAccount(now:) -> [UpdatePullRequest]` with merge requests of `gitlab.example.com`, one of them in `platform/tools/cli`; new `L10n` keys `accountPlatform`, `platformGitHub`, `platformGitLab`, `accountTokenHelpGitLab`, `accountHostPromptGitLab`, `accountInvalidHostGitLab`.

- [ ] **Step 1: Write the failing tests.**
  - Core, Review Focus 5: a pull request in `platform/tools/cli` is hidden by the ignore entry `Platform/Tools/CLI`, found by the filter text `tools/cli`, grouped under the full name `platform/tools/cli`, and sorted by it; `MockData.gitLabAccount` has platform `.gitLab`, the host `gitlab.example.com` in every id and URL, and one repository whose owner contains a slash.
  - App: every new key has an English and a German text (the existing localization test covers new keys; extend its list if it has one); the display text for the group header of a three-part path with and without the host.

- [ ] **Step 2: Run the tests.** Expected: the new ones fail.

- [ ] **Step 3: Implement.**
  - "Add account" gets a platform picker (GitHub, GitLab) above host and login. For GitLab the host field is empty with the prompt `gitlab.example.com`.
  - The form of the selected account shows its platform as a picker too. For an account with `usesCLI == false` the credential source picker and the `gh` path field are not shown, and the text under the token field is `accountTokenHelpGitLab`: English "A personal access token with the scope read_api. It can only read.", German "Ein persönliches Zugriffstoken mit dem Scope read_api. Es kann nur lesen."
  - The refusal text for `.invalidHost` on a GitLab account is `accountInvalidHostGitLab`: English "Enter the host name only, for example gitlab.example.com. A port or a path is not supported.", German "Nur den Hostnamen eingeben, zum Beispiel gitlab.example.com. Ein Port oder ein Pfad wird nicht unterstützt."
  - Views take every decision from the controller or the account (`usesCLI`); they contain no `if platform == ...` logic beyond choosing which fields to show from those values.
  - Previews: "Add account, GitLab", "GitLab account" (form), "Popover with a GitLab account" (three-part path in a group header), backed by the mock adapter and `MockData.gitLabAccount`. The existing preview "Account with unknown platform" must use a platform this version still does not know (`azure`).

- [ ] **Step 4: Run `xcodegen generate` if files were added, then `scripts/check.sh` and the Linux check.** Expected: all pass.

- [ ] **Step 5: Commit.** `feat(app): add and edit GitLab accounts in Settings`

---

### Task 6: Diagnostics for a GitLab account

**Files:**
- Modify: `App/Sources/Services/Diagnostics.swift`, `App/Sources/Services/DiagnosticsReport.swift`, `App/Sources/Views/DiagnosticsSection.swift`, `App/Sources/Localization/L10n.swift`, both `Localizable.strings`, `App/Sources/Previews/PreviewSupport.swift`
- Test: `AppTests/DiagnosticsTests+Accounts.swift`

**Interfaces:**
- Consumes: `usesCLI`; `RefreshDiagnostics` with `securityAlertsReadable == nil` and `tokenCanWrite == nil` from the GitLab adapter; an adapter that is no `RateLimitReporting`.
- Produces: new `L10n` keys `diagSecurityTitleAndLabel`, `diagRateLimitNotReported`, `diagPermissionsGitLab`.

- [ ] **Step 1: Write the failing tests** with a GitLab account and a stub adapter:
  - No `gh` check appears for the account, and `gh` is not started.
  - The token check says whether the keychain holds a token; it never shows the token.
  - The security line reads `diagSecurityTitleAndLabel`: English "Security updates are recognised by [SECURITY] in the title and the label security; GitLab reports no linked alerts.", German "Security-Updates werden an [SECURITY] im Titel und am Label security erkannt; GitLab meldet keine verknüpften Alerts."
  - The budget line reads `diagRateLimitNotReported`: English "GitLab reports no request budget.", German "GitLab meldet kein Anfrage-Budget."
  - The permission line reads `diagPermissionsGitLab`: English "GitLab does not report what the token may do. Use a token with the scope read_api only.", German "GitLab meldet nicht, was das Token darf. Verwende ein Token nur mit dem Scope read_api."
  - Owners, request count, fetched and update counts, skipped entries and partial errors appear as for GitHub; with names switched off, owner names and project paths are not in the copied report.
  - The checks of a GitHub account are unchanged (the existing tests stay green untouched).

- [ ] **Step 2: Run the tests.** Expected: the new ones fail.

- [ ] **Step 3: Implement.** The runner decides from `usesCLI` and from what the adapter conforms to and reports, not from the platform name. Add the preview "Diagnostics, GitLab account".

- [ ] **Step 4: Run `scripts/check.sh`.** Expected: `All checks passed.`

- [ ] **Step 5: Commit.** `feat(app): explain a GitLab account in Diagnostics`

---

### Task 7: Documentation

**Files:**
- Create: `docs/adr/0022-gitlab-adapter.md`; modify `docs/adr/README.md`
- Modify: `AGENTS.md`, `docs/SPEC.md`, `README.md`, `docs/TROUBLESHOOTING.md`, `docs/MANUAL-CHECKLIST.md`

**Interfaces:**
- Consumes: the facts of Tasks 1 to 6 as built (read their report files and the code; where the code differs from this plan, the code is described).

- [ ] **Step 1: Write ADR 0022** in the form of ADR 0021: context; decision (own target and client, approach A and why not B or C; membership-based discovery; the mapping for CI, review, conflicts, security; token from the keychain with `read_api`; HTTPS on port 443 without a path prefix; 18.0 Community Edition as the floor and how fields were verified; no rate limit report; no token rights report); consequences and known limits (no server-side filter, cost grows with member projects; "review required" only with approval rules; no Dependabot on GitLab; no vulnerability reports; what delivery 3 should extract from the two clients).

- [ ] **Step 2: Reword the rules in `AGENTS.md`** as the spec's "Rules that change" says, and add `Packages/MaintenanceCore/Sources/GitLabAdapter` and `docs/GITLAB-QUERIES.md` to the repository map and to the rule about verifying GraphQL fields.

- [ ] **Step 3: Update `docs/SPEC.md`** (M7 delivery 2 done; the GitLab mapping; nested groups; the module table), `README.md` (GitLab among the platforms, the token and its scope), `docs/TROUBLESHOOTING.md` (token expired or without `read_api`; certificate not trusted, the authority belongs into the system keychain, the app never weakens the check; host with port or path; "Field ... doesn't exist" means an instance older than 18.0; a project is missing because the account is no member; no budget shown).

- [ ] **Step 4: Add the section "GitLab" to `docs/MANUAL-CHECKLIST.md`**, to be run by the owner on his instances (Community and Enterprise where he has both): create a token with `read_api` only; add the account; Test Connection; compare the list with the instance for a Renovate merge request, a draft, a failed pipeline, a conflict, one he approved, a project reached through a group, one reached directly, a project in a subgroup; the counter; open a link; ignore a three-part project; Diagnostics; remove the account and check the keychain entry is gone; the same with a wrong token and with the network off.

- [ ] **Step 5: Run `scripts/check.sh`.** Expected: `All checks passed.`

- [ ] **Step 6: Commit.** `docs: record the GitLab adapter (ADR 0022)`
