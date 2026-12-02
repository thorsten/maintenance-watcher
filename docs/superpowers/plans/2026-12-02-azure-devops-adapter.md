# Azure DevOps Adapter Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An account of the platform Azure DevOps (cloud, one organisation per account) is read into the same list and counter as the GitHub and GitLab accounts.

**Architecture:** A new package target `AzureDevOpsAdapter`, a sibling of the two adapters, with its own REST client that can only send a GET, its endpoints, response types and mapping. It fills the core's `PullRequestSnapshot`; classification, merge, cache and counter stay in the core. The app learns the platform in settings, credentials, the adapter factory, the link rule and the account form.

**Tech Stack:** Swift 6, Foundation only in the package (builds on Linux), Swift Testing, SwiftUI in the app, Azure DevOps REST API 7.1 (`GET https://dev.azure.com/<organisation>/…`).

**Spec:** `docs/superpowers/specs/2026-12-02-azure-devops-adapter-design.md`

## Global Constraints

- The app never writes to a hosting platform. `PlatformAdapter` gets no write method.
- Inside `Packages/MaintenanceCore/Sources/AzureDevOpsAdapter` the strings `httpMethod`, `httpBody`, `"POST"`, `"PUT"`, `"PATCH"`, `"DELETE"` and any upload call do not occur. Requests leave that target in `RESTClient.swift` only. `scripts/check-read-only.sh` must pass.
- The sources and behaviour of `GitHubAdapter` and `GitLabAdapter` do not change. `AccountRefresh` and `IgnoreList` in the core do not change.
- Azure DevOps knowledge lives in the new target only. The core gets one generic addition (a path prefix in `LinkPolicy`); the app gets the platform case and the form.
- The host is `dev.azure.com`, fixed. No Azure DevOps Server, no `visualstudio.com`.
- The token is a personal access token from the keychain, sent as `Authorization: Basic <base64(":" + token)>` to `dev.azure.com` only. The only scope named anywhere is "Code (Read)".
- `MaintenanceCore` and `AzureDevOpsAdapter` import Foundation only (`FoundationNetworking` behind `#if canImport`) and build and pass `swift test` on Linux.
- Tokens never reach logs, error messages, settings files or the UI. No error text contains a response body.
- Everything read from Azure DevOps is untrusted input: plain text, `Text(verbatim:)`, links only to `https://dev.azure.com/<organisation of a configured account>/…`.
- Every endpoint, parameter and field is read in Microsoft's REST reference, version 7.1, before use and recorded in `docs/AZURE-DEVOPS-REQUESTS.md` with the day it was checked. Nothing is written from memory.
- Test-first for all package code. Fixtures, never live calls. No test touches the network, the real keychain, login items, the notification centre, the settings file or `gh`.
- Every UI state has a preview backed by the mock adapter. Views contain no logic. Every text has an `L10n` key in English and German.
- SwiftLint limits: line 120, function body 50, type body 250, file 400, identifiers 3 to 40 characters.
- Conventional Commits, subject at most 72 characters, small commits, no `Co-Authored-By` trailer. Never push, never tag. `CHANGELOG.md` is not edited by hand.
- After every task: `scripts/check.sh` ends with `All checks passed.`; after every task that touches `Packages`, also the Linux check:
  `docker run --rm -v "$PWD":/src:ro swift:6.3-noble bash -c 'cp -r /src/Packages /tmp/P && rm -rf /tmp/P/MaintenanceCore/.build && cd /tmp/P/MaintenanceCore && swift test 2>&1 | grep -E "error:|✘|Test run with"'`
- New files in `App` or `AppTests` need `xcodegen generate` before the app tests run.
- **Hard stop:** Tasks 3 to 8 do not start before the owner has reported the results of Task 2.

## Review Focus

1. **The sign-in page instead of JSON.** Azure DevOps answers a bad token with 203 or 302 and HTML. Expected: `.auth`, no decoding error text, no redirect followed, the token sent nowhere else. Test in Task 1.
2. **Names that are not path-safe.** A project `My Project`, a repository `a/b`, `50% done`, `..`, a name with `?` or `#`. Expected: each lands percent-encoded in exactly one path segment of the request and of the built link; none changes host, path depth or query. Tests in Tasks 1 and 3.
3. **Nulls and missing fields.** A pull request without `createdBy`, without `reviewers`, without `mergeStatus`, a repository without `webUrl` or `project`, a thread without `comments`, a comment without `author` or `content`. Expected: shown with empty or `none` values, or skipped and counted; never a failed refresh. Tests in Tasks 3 and 4.
4. **Paging that does not end.** A project answers a full page forever, or the same page again. Expected: the loop ends when a page adds no new pull request and after a fixed number of pages (50). Test in Task 4.
5. **Two accounts, same host, same names.** Organisations `alpha` and `beta` both have `Web/app` with pull request 7. Expected: two rows, two ids, each link opens under its own organisation, ignoring one hides one. Tests in Tasks 4 and 5.

---

### Task 1: Package target, REST client and read-only check

**Files:**
- Modify: `Packages/MaintenanceCore/Package.swift` (product, target and test target `AzureDevOpsAdapter[Tests]`, resources `Fixtures`, as the GitLab entries)
- Create: `Packages/MaintenanceCore/Sources/AzureDevOpsAdapter/RESTClient.swift`, `Endpoint.swift`
- Create: `Packages/MaintenanceCore/Tests/AzureDevOpsAdapterTests/StubURLProtocol.swift` (copy of the GitLab test target's), `Support.swift`, `ClientTests.swift`, `Fixtures/README.md`, `Fixtures/sign-in.html`
- Modify: `scripts/check-read-only.sh`, `scripts/check.sh`
- Create: `scripts/test-read-only.sh`

**Interfaces:**
- Consumes: `AdapterError`, `RateLimitStatus` from `MaintenanceCore`.
- Produces (internal to the module unless marked):

```swift
public typealias TokenProvider = @Sendable () async throws -> String

/// One GET. No method, no body: the type cannot express a write.
struct Endpoint: Hashable, Sendable {
    var path: [String]            // raw segments after the organisation; encoded by the client
    var query: [URLQueryItem]     // api-version included
}

actor RESTClient {
    static let host = "dev.azure.com"
    init(organization: String, tokenProvider: @escaping TokenProvider, session: URLSession,
         maxConcurrentRequests: Int = 6, now: @escaping @Sendable () -> Date)
    /// Letters, digits, hyphens; no hyphen first or last; 1 to 50 characters.
    static func isValidOrganization(_ name: String) -> Bool
    /// `https://dev.azure.com/<organisation>/<segments>?<query>`; nil for an invalid organisation.
    static func url(for endpoint: Endpoint, organization: String) -> URL?
    func get<Payload: Decodable & Sendable>(_ endpoint: Endpoint, as type: Payload.Type) async throws -> Payload
    /// The latest budget the service reported; nil until a rate limit header arrived.
    func rateLimit() -> RateLimitStatus?
    var requestCount: Int { get }
}
```

- [ ] **Step 1: Write the failing client tests** in `ClientTests.swift`, with `makeClient(_ stub: Stub, organization: String = "contoso", clock: TestClock) -> RESTClient` in `Support.swift`:
  - `url`: `Endpoint(path: ["My Project", "_apis", "git", "a/b"], query: [.init(name: "api-version", value: "7.1")])` gives `https://dev.azure.com/contoso/My%20Project/_apis/git/a%2Fb?api-version=7.1`; segments `50% done`, `..`, `x?y#z` each stay one encoded segment (`50%25%20done`, `%2E%2E`, `x%3Fy%23z`); the URL's host is always `dev.azure.com` and its path component count is organisation + segments.
  - `isValidOrganization`: true for `contoso`, `a-b-1`; false for ``, `-a`, `a-`, `a.b`, `a/b`, `https://dev.azure.com/a`, 51 characters.
  - request shape: method is `GET`, `httpBody` and body stream are nil, header `Authorization` equals `Basic ` + base64 of `:token`, `Accept: application/json`, no `Cookie` header; `httpShouldHandleCookies` is false.
  - errors: 401 → `.auth`; 203 with `sign-in.html` → `.auth`; 302 with `Location: https://login.microsoftonline.com/…` → `.auth` and the stub saw exactly one request; 403 → `.auth`; 429 with `Retry-After: 30` → `.rateLimited(resetAt: now + 30)`; 429 with `Retry-After: 99999` → reset at now + 3600; 429 without header → now + 60; 404 → `.unexpected` whose text contains `contoso` and "not found"; 500 with a body `secret-body` → `.unexpected` whose text contains neither the body nor the token; URL error `.notConnectedToInternet` → `.network`; empty token and a throwing provider → `.auth` with no request sent; 200 with invalid JSON → `.unexpected`.
  - rate limit: an answer 200 with `X-RateLimit-Limit: 200`, `X-RateLimit-Remaining: 40`, `X-RateLimit-Reset: <epoch>` makes `rateLimit()` return those; before any such header it is nil; 200 with only `Retry-After: 20` gives remaining 0 and reset now + 20, and `get` returns without waiting (the test clock did not advance, the call returned).
  - slots: with `maxConcurrentRequests: 2` and five parallel `get` calls the stub never sees more than two in flight.
- [ ] **Step 2: Run** `swift test --package-path Packages/MaintenanceCore --filter AzureDevOpsAdapterTests`. Expected: build failure, `RESTClient` not found.
- [ ] **Step 3: Implement `Endpoint` and `RESTClient`.** Model it on `GitLabAdapter/GraphQLClient.swift` for slots, the redirect refusal delegate, the backoff rule (finite, not in the past, at most one hour, else 60 seconds) and `blockedUntil`. Build the URL with `URLComponents.percentEncodedPath`, encoding each segment with an allowed set of unreserved characters only (letters, digits, `-`, `_`, `~`; a `.` is encoded too). Never assign `httpMethod`.
- [ ] **Step 4: Run** the same filter. Expected: all client tests pass.
- [ ] **Step 5: Extend `scripts/check-read-only.sh`.** Add `Packages/MaintenanceCore/Sources/AzureDevOpsAdapter/RESTClient.swift` to the files that may send a request (the network pattern), keep it out of `graphql_clients`, and add one block: `grep -rnE 'httpMethod|httpBody|"(POST|PUT|PATCH|DELETE)"|\.upload\(|uploadTask' Packages/MaintenanceCore/Sources/AzureDevOpsAdapter` must find nothing, else report "the Azure DevOps adapter can only read: no method, no body.".
- [ ] **Step 6: Write `scripts/test-read-only.sh`** in the style of `scripts/test-commit-msg.sh`: copy `App/Sources`, `Packages/MaintenanceCore/Sources` and `scripts/check-read-only.sh` to a temp directory; assert the check passes there; then, one at a time, append `request.httpMethod = "POST"` to a file in the Azure target, add `request.httpBody = Data()`, and add a `session.data(for:)` call to `Mapping.swift`-like new file in that target, and assert the check fails each time. Call it from `scripts/check.sh` after the read-only check, also with `--core-only`.
- [ ] **Step 7: Run** `scripts/check.sh` and the Linux check. Expected: `All checks passed.` and no `error:` line.
- [ ] **Step 8: Commit** `feat(core): add the Azure DevOps target with a read-only REST client`.

### Task 2: The owner's three checks (hard stop)

**Files:**
- Create: `docs/AZURE-DEVOPS-REQUESTS.md`

**Interfaces:**
- Produces: three recorded answers that Tasks 3 and 4 depend on: (a) the endpoint and field that give the user's identity id with "Code (Read)"; (b) whether the pull request list carries `labels`; (c) the shape of a build validation's policy evaluation record and whether the endpoint answers with "Code (Read)".

- [ ] **Step 1: Read the reference pages not yet read** (single pull request, policy types / policy configurations, anything Microsoft documents on `_apis/connectionData`) and start `docs/AZURE-DEVOPS-REQUESTS.md` with one section per endpoint: URL template, parameters used, fields read, scope, link to the reference page, day checked. Correct the `api-version` strings in the commands below from what the reference says.
- [ ] **Step 2: Hand the owner these commands.** He runs them in his own terminal, outside the agent session. The token is typed into a shell variable and never echoed; the commands print status codes and key names only, no values.

```sh
read -rs AZP                       # paste a token with "Code (Read)" only, then Return
ORG=<organisation>; PROJECT=<project>; PR=<id of an open pull request with a build validation>
# a) identity: status code, then the key names
curl -sS -o /dev/null -w '%{http_code}\n' -u ":$AZP" "https://dev.azure.com/$ORG/_apis/connectionData?api-version=7.1-preview"
curl -sS -u ":$AZP" "https://dev.azure.com/$ORG/_apis/connectionData?api-version=7.1-preview" | jq '{keys: keys, authenticatedUser: (.authenticatedUser | keys)}'
# b) labels in the list: status code, then the shape
curl -sS -o /dev/null -w '%{http_code}\n' -u ":$AZP" "https://dev.azure.com/$ORG/$PROJECT/_apis/git/pullrequests?searchCriteria.status=active&\$top=5&api-version=7.1"
curl -sS -u ":$AZP" "https://dev.azure.com/$ORG/$PROJECT/_apis/git/pullrequests?searchCriteria.status=active&\$top=5&api-version=7.1" \
  | jq '{count, keys: (.value[0] | keys), hasLabels: (.value | map(has("labels")) | any)}'
# c) policy evaluations: status code, then the records without names
PROJECT_ID=<the project's id, a UUID from the project settings or from .value[0].repository.project.id of b>
EVAL="https://dev.azure.com/$ORG/$PROJECT/_apis/policy/evaluations?artifactId=vstfs:///CodeReview/CodeReviewId/$PROJECT_ID/$PR&api-version=7.1-preview.1"
curl -sS -o /dev/null -w '%{http_code}\n' -u ":$AZP" "$EVAL"
curl -sS -u ":$AZP" "$EVAL" | jq '[.value[] | {status, typeId: .configuration.type.id, typeName: .configuration.type.displayName, isBlocking: .configuration.isBlocking}]'
unset AZP
```

- [ ] **Step 3: STOP and wait for the owner's report.** Do not go on to Task 3.
- [ ] **Step 4: Record the report** in `docs/AZURE-DEVOPS-REQUESTS.md` under "Checked on the owner's organisation", without organisation, project, user names or ids (policy type ids are Microsoft's and may be recorded). If (a) failed: stop again and ask the owner for the fallback; write his decision into the document; Tasks 3 and 4 use what he decided. If (b) is "no labels": note it; Task 4 then does not filter early by label and Task 8 writes the limitation into Troubleshooting. If (c) failed with "Code (Read)": stop and ask the owner.
- [ ] **Step 5: Commit** `docs: record the Azure DevOps requests and the owner's checks`.

### Task 3: Endpoints, response types and mapping

**Files:**
- Create: `Packages/MaintenanceCore/Sources/AzureDevOpsAdapter/Endpoints.swift`, `Responses.swift`, `Mapping.swift`
- Create: `Packages/MaintenanceCore/Tests/AzureDevOpsAdapterTests/MappingTests.swift`, `EndpointTests.swift`, `Fixtures/*.json` (written from the reference, named in `Fixtures/README.md` as such, until the owner provides recorded answers)

**Interfaces:**
- Consumes: `Endpoint` (Task 1); the results of Task 2.
- Produces:

```swift
enum Endpoints {
    static func identity() -> Endpoint                                   // as Task 2 (a) established
    static func repositories() -> Endpoint                               // _apis/git/repositories
    static func pullRequests(project: String, top: Int, skip: Int) -> Endpoint   // status=active
    static func pullRequest(project: String, repositoryID: String, id: Int) -> Endpoint
    static func policyEvaluations(projectID: String, pullRequestID: Int) -> Endpoint
    static func threads(project: String, repositoryID: String, id: Int) -> Endpoint
    static let all: [String]   // the path templates, for the documentation test
}

struct ListEnvelope<Item: Decodable & Sendable>: Decodable, Sendable { var value: [LossyItem<Item>] }
struct Identity: Decodable, Sendable { var id: String; var displayName: String? }
struct Repository: Decodable, Sendable { id, name, webUrl: String?, isFork: Bool?, isDisabled: Bool?, project: Project? }
struct Project: Decodable, Hashable, Sendable { var id: String; var name: String }
struct PullRequest: Decodable, Sendable { pullRequestId, title, description, sourceRefName, isDraft, mergeStatus,
    creationDate, createdBy: Identity?, reviewers: [Reviewer]?, labels: [Label]?, forkSource: ForkSource?, repository: Repository? }
struct Reviewer: Decodable, Sendable { var id: String?; var vote: Int? }
struct PolicyEvaluation: Decodable, Sendable { var status: String?; var typeID: String? }   // configuration.type.id
struct Thread: Decodable, Sendable { var isDeleted: Bool?; var comments: [ThreadComment]? }
struct ThreadComment: Decodable, Sendable { author: Identity?, content: String?, commentType: String?, isDeleted: Bool?, lastUpdatedDate: Date? }

enum PolicyTypes { static let build: Set<String>; static let status: Set<String>; static let reviewers: Set<String> }  // ids from the reference

enum Mapping {
    static func headBranch(_ ref: String?) -> String                      // strips "refs/heads/"
    static func mergeable(_ status: String?) -> Mergeable
    static func ci(_ records: [PolicyEvaluation]) -> CIStatus
    static func review(reviewers: [Reviewer], me: String, records: [PolicyEvaluation]) -> ReviewState
    static func webURL(organization: String, project: String, repository: String, id: Int) -> URL?
    static func repositoryRef(_ repository: Repository, organization: String) -> RepositoryRef?
    static func isFromFork(_ pullRequest: PullRequest) -> Bool
    static func comments(_ threads: [Thread], creatorID: String?, author: String) -> [PullRequestComment]
    static func snapshot(list: PullRequest, detail: PullRequest?, repository: RepositoryRef,
                         organization: String, me: String, records: [PolicyEvaluation],
                         threads: [Thread]) -> PullRequestSnapshot?
}
```

- [ ] **Step 1: Write the failing mapping tests**, table-driven:
  - `headBranch`: `refs/heads/renovate/lodash-4.x` → `renovate/lodash-4.x`; `renovate/x` unchanged; nil → ``.
  - `mergeable`: `conflicts` → `.conflicting`; `succeeded` → `.clean`; `queued`, `notSet`, `rejectedByPolicy`, `failure`, nil, `whatever` → `.unknown`.
  - `ci`, in this order: any build or status record `rejected` or `broken` → `.failing`; else any `queued` or `running` → `.pending`; else at least one `approved` → `.passing`; only `notApplicable`, no build/status record, a record of a reviewer type, an unknown type id → `.none`.
  - `review`, in this order: my vote 10 or 5 → `.approved`; my vote -5 or -10 → `.changesRequested`; a reviewer-policy record `queued`, `running`, `rejected` or `broken` → `.reviewRequired`; reviewer-policy `approved` or `notApplicable`, or none → `.none`. Another reviewer's vote 10 with mine 0 → not approved. My id compared without case. Empty `me` → never approved.
  - `webURL`: `("contoso", "My Project", "a/b", 7)` → `https://dev.azure.com/contoso/My%20Project/_git/a%2Fb/pullrequest/7`.
  - `repositoryRef`: owner `contoso/My Project`, name, host `dev.azure.com`, `webURL` from `webUrl`; nil when `webUrl` is missing, not `https`, on another host, or its first path segment is not the organisation (compared without case); nil without `project`.
  - `isFromFork`: no `forkSource` → false; `forkSource.repository.id` equal to the target's id → false; another id → true.
  - `comments`: only comments with `commentType == "text"`, not deleted, in a thread not deleted, whose `author.id` equals `creatorID` without case; each result's `author` is the passed `author` string; `creatorID` nil or empty → `[]`; a comment without content → skipped.
  - `snapshot`: `number` = `pullRequestId`; `body` and `labels` from `detail` when present, else from `list`; `author` = `createdBy.displayName` or ``; `createdAt` = `updatedAt` = `creationDate`; `commitMessages` empty; `hasLinkedSecurityAlert` false; nil when `pullRequestId` is not positive or the link cannot be built.
- [ ] **Step 2: Write the failing endpoint tests**: each function's path segments and query items exactly as recorded in `docs/AZURE-DEVOPS-REQUESTS.md`; `pullRequests` carries `searchCriteria.status=active`, `$top`, `$skip`; `policyEvaluations` carries `artifactId=vstfs:///CodeReview/CodeReviewId/<projectID>/<id>`; every endpoint has an `api-version` item. A decoding test per fixture: a list whose `value` holds one malformed item and one good item decodes to one item (`LossyItem`).
- [ ] **Step 3: Run** the filter `AzureDevOpsAdapterTests`. Expected: build failure.
- [ ] **Step 4: Implement** the three files. Dates: ISO 8601 with and without fractional seconds, as the GitLab client's decoder does.
- [ ] **Step 5: Run** the filter, then `scripts/check.sh` and the Linux check. Expected: pass.
- [ ] **Step 6: Commit** `feat(core): map Azure DevOps pull requests to snapshots`.

### Task 4: The adapter

**Files:**
- Create: `Packages/MaintenanceCore/Sources/AzureDevOpsAdapter/AzureDevOpsAdapter.swift`, `AzureDevOpsAdapter+Requests.swift`
- Create: `Packages/MaintenanceCore/Tests/AzureDevOpsAdapterTests/FakeAzureDevOps.swift`, `AdapterTests.swift`, `FailureTests.swift`, `AgentStatusTests.swift`, `ReadOnlyTests.swift`

**Interfaces:**
- Consumes: `RESTClient`, `Endpoints`, `Mapping` (Tasks 1 and 3); `OriginClassifier`, `ClassificationRules`, `Scope`, `UpdatePullRequest` and the pipeline from snapshot to `UpdatePullRequest` exactly as `GitLabAdapter.listUpdatePullRequests` uses them.
- Produces:

```swift
public struct AzureDevOpsAdapter: PlatformAdapter, OwnerDiscovering, DiagnosticsReporting, RateLimitReporting {
    public let platform: Platform = .azureDevOps
    public static let host = "dev.azure.com"
    public let organization: String
    public struct Limits: Hashable, Sendable {
        public init(pullRequestPageSize: Int = 100, maxPagesPerProject: Int = 50, maxConcurrentRequests: Int = 6)
    }
    public init(organization: String, tokenProvider: @escaping TokenProvider,
                rules: ClassificationRules = .default, session: URLSession = .shared,
                limits: Limits = Limits(), now: @escaping @Sendable () -> Date = { Date() })
    public static func isValidOrganization(_ name: String) -> Bool   // forwards to RESTClient
}
```

  `FakeAzureDevOps` is to this target what `FakeGitLab` is to GitLab's: it holds projects, repositories, pull requests, evaluations and threads, answers by URL path, records every request, and offers `makeAdapter(_ stub:, organization: String = "contoso", limits:, clock:)` with one request at a time by default.

- [ ] **Step 1: Write the failing adapter tests** against the fake:
  - `checkAuth` returns `AccountInfo(login: <identity id or name as Task 2 established>, displayName:)`.
  - `discoverOwners`: project names that have a repository, sorted without regard to case; a project without a repository is absent.
  - Refresh order and count: identity, repositories, one list request per switched-on project, then per update pull request exactly two requests (detail, evaluations), then threads per agent pull request. A feature pull request causes no detail request.
  - Scope: an excluded project is not asked; an extra repository `RepositoryRef(owner: "contoso/Other", name: "tool")` makes project `Other` asked even when excluded, and only that repository's pull requests of it are kept; an extra repository under another organisation is ignored.
  - Forks and disabled repositories dropped by default, kept with `includeForks` / `includeArchived`.
  - Paging: three pages of size 2; a project that repeats the same full page ends after the page that adds nothing; a project that always answers a new full page ends after `maxPagesPerProject` and names the project in `partialErrors`.
  - Duplicate pull request across pages kept once.
  - Two accounts' worth: organisations `alpha` and `beta` with `Web/app` pull request 7 give snapshots with different `repository.fullName` and different links.
  - `renovate/configure` is not listed; a Renovate pull request with a package table longer than 400 characters in the detail's description parses all packages (the list fixture cuts the description at 400).
  - Rate limit: after an answer with the three headers, `rateLimitStatus()` returns them; without, nil.
  - Diagnostics: `requestCount`, `repositoriesRead`, `fetchedPullRequests`, `updatePullRequests`, `skippedPullRequests`, `agentPullRequests`, `agentStatusComments` match the fake's content; `securityAlertsReadable` and `tokenCanWrite` are nil.
- [ ] **Step 2: Write the failing failure tests**: a project list answering 403 or 404 → that project in `partialErrors`, the others listed; a detail request answering 404 → the pull request is left out, no error; an evaluations request answering 403 or 500 → the pull request is listed with `ci == .none`, review from the votes, one partial error; a threads request failing → listed without comments, one partial error; identity answering 401 → the refresh throws `.auth`; repositories answering 429 → `.rateLimited`; the organisation `bad/org` → `.unexpected` with no request sent; an organisation without repositories → `[]`; pull requests with null `createdBy`, `reviewers`, `mergeStatus` are listed; a repository without `webUrl` is skipped and counted.
- [ ] **Step 3: Write the failing agent status tests**: a status comment by the creator's id on an agent pull request (label `maintenance-agent` or branch `maintenance/…`) is read and folds its `supersedes`; the same comment by another id is not passed on, also when that author's display name equals the creator's; no threads request for a pull request from a fork; system and deleted comments are left out; no threads request for a Renovate pull request.
- [ ] **Step 4: Write the failing read-only test**: after a full refresh against a fake with every kind of content, every recorded request has the method `GET`, no body, the host `dev.azure.com`, a path starting with `/contoso/`, and its path template is one of `Endpoints.all`; and every entry of `Endpoints.all` appears in `docs/AZURE-DEVOPS-REQUESTS.md` (read from the repository as GitLab's `documentedQueries` test does).
- [ ] **Step 5: Run** the filter. Expected: build failure.
- [ ] **Step 6: Implement the adapter.** Follow `GitLabAdapter` for the last-refresh diagnostics box and the concurrent helper. If Task 2 found no `labels` in the list, the early filter runs without labels and the label-only case is covered after the detail request instead (then every pull request of a project needs its detail; if so, stop and report to the owner before building it).
- [ ] **Step 7: Run** the filter, `scripts/check.sh`, the Linux check. Expected: pass.
- [ ] **Step 8: Commit** `feat(core): read Azure DevOps pull requests`.

### Task 5: The app knows the platform

**Files:**
- Modify: `Packages/MaintenanceCore/Sources/MaintenanceCore/Logic/LinkPolicy.swift`; test in `Packages/MaintenanceCore/Tests/MaintenanceCoreTests` next to the existing link policy tests
- Modify: `project.yml` (product `AzureDevOpsAdapter`), `App/Sources/AdapterFactory.swift`, `App/Sources/Settings/AccountSettings.swift`, `App/Sources/AppController+Accounts.swift`, `App/Sources/AppController+Settings.swift`, `App/Sources/PullRequestListModel+Accounts.swift`
- Create: `AppTests/AccountSettingsTests+AzureDevOps.swift`, `AppTests/AppControllerTests+AzureDevOps.swift`; modify `AppTests/AdapterFactoryTests.swift` and the tests that use `"azure"` only where they break

**Interfaces:**
- Consumes: `AzureDevOpsAdapter.init(organization:tokenProvider:rules:session:)`, `AzureDevOpsAdapter.isValidOrganization`, `AzureDevOpsAdapter.host`.
- Produces:

```swift
// core, generic
public static func allows(_ url: URL, host: String, firstPathSegment: String?) -> Bool
//   nil → as allows(_:host:); otherwise the URL's first path segment must equal it without case

// app
extension AppSettings.Account {
    static let platforms: [Platform] = [.gitHub, .gitLab, .azureDevOps]      // stored name "azuredevops"
    var organization: String?        // login, for .azureDevOps; nil for the others
    var linkPathPrefix: String?      // organization for .azureDevOps; nil for the others
    var normalized: Self             // additionally: host forced to "dev.azure.com", login trimmed, for .azureDevOps
}
// AccountRefusal gets a case .invalidOrganization
```

- [ ] **Step 1: Write the failing core test**: `allows(https://dev.azure.com/contoso/P/_git/r/pullrequest/1, host: "dev.azure.com", firstPathSegment: "contoso")` true; with `"Contoso"` true; with `"other"` false; `https://dev.azure.com/` and `https://dev.azure.com/contoso-evil/x` false for `contoso`; `firstPathSegment: nil` behaves as the two-argument form.
- [ ] **Step 2: Write the failing app tests**:
  - Settings: `"platform": "azuredevops"` (also `"AzureDevOps"`) is known and usable; `"azure"` still is not; `normalized` forces the host to `dev.azure.com`; `usesCLI` false; `identity` differs for two organisations; `canAdd` refuses the same organisation twice.
  - Validation: adding or saving with login ``, `-a`, `a.b`, `https://dev.azure.com/contoso`, `contoso.visualstudio.com` → `.invalidOrganization`; `contoso` accepted.
  - `adapterScope`: extra `My Project/my repo` → `RepositoryRef(host: "dev.azure.com", owner: "<org>/My Project", name: "my repo", webURL: https://dev.azure.com/<org>/My%20Project/_git/my%20repo)`; `a/b/c` → project `a`, repository `b/c`; ``, `x`, `/r`, `p/` and an entry with a control character are left out.
  - Factory: an Azure DevOps account gets an `AzureDevOpsAdapter` with the login as organisation; `gh` is never started for it (the test's CLI double records no call), also with `credentialSource` set to the CLI.
  - Token: changing the organisation keeps `hasToken`, leaves `canSaveDraftToken` true and `needsTokenAgain` false, and drops the account's list; changing the platform to or from Azure DevOps behaves as a host change does today.
  - Links: with accounts `alpha` and `beta`, a pull request under `alpha/…` opens; one whose link is `https://dev.azure.com/gamma/…` does not; a pull request whose repository owner starts with `alpha/` but whose link is under `beta` does not; `allowsLink(_ url:)` for a notification follows the same rule. GitHub and GitLab link tests are unchanged.
  - Ignore: ignoring `alpha/Web/app` hides that row and not `beta/Web/app`.
- [ ] **Step 3: Run** the core filter and, after `xcodegen generate`, the app tests. Expected: failures.
- [ ] **Step 4: Implement.** In `allowsLink(of:)` the account is matched by host and, when it has a `linkPathPrefix`, by the repository owner's first part; the URL is then checked with that prefix. `hostEdited` stays about platform and host.
- [ ] **Step 5: Run** `scripts/check.sh` and the Linux check. Expected: pass.
- [ ] **Step 6: Commit** `feat(app): use an Azure DevOps account`.

### Task 6: Account form, texts, mock data and previews

**Files:**
- Modify: `App/Sources/Views/Settings/AccountsPane.swift`, `AccountDetail.swift`, `App/Sources/Views/DisplayText.swift`, `App/Sources/Localization/L10n.swift`, `App/Resources/en.lproj` and `de.lproj` strings, `App/Sources/Previews/PreviewSupport.swift`, the mock data in `Packages/MaintenanceCore/Sources/MaintenanceCore/Mock`, the Refresh pane's ignore field help
- Modify: `AppTests/DisplayTextTests.swift`, `AppTests/LocalizationTests.swift`

**Interfaces:**
- Consumes: Task 5's `organization`, `.invalidOrganization`.
- Produces: `L10n` keys `platformAzureDevOps`, `accountOrganization`, `accountOrganizationPrompt`, `accountInvalidOrganization`, `accountTokenHelpAzureDevOps`, `accountTokenOtherOrganization`, `scopeProjects`, `scopeExtraAzureDevOps`, `ignoreHelpAzureDevOps`; `MockData.azureDevOpsAccount`; `PreviewData.withAzureDevOps()`.

- [ ] **Step 1: Write the failing tests**: `DisplayText` gives the platform name "Azure DevOps", the organisation label and prompt, the extra-repositories label `project/repository`, the projects label for the owner switches, and `.invalidOrganization` its text; every new key has an English and a German wording (the existing localisation test covers it once the keys exist). Exact wordings:
  - `accountInvalidOrganization`: "Enter the organisation's name only, for example contoso. An address is not supported." / „Gib nur den Namen der Organisation ein, zum Beispiel contoso. Eine Adresse wird nicht unterstützt."
  - `accountTokenHelpAzureDevOps`: "A personal access token for this organisation with the scope Code (Read) and nothing else." / „Ein persönliches Zugriffstoken für diese Organisation mit dem Bereich Code (Lesen) und sonst nichts."
  - `accountTokenOtherOrganization`: "The stored token stays. If it is not valid for this organisation, enter a new one." / „Das gespeicherte Token bleibt. Gilt es nicht für diese Organisation, gib ein neues ein."
  - `ignoreHelpAzureDevOps`: "Azure DevOps: organisation/project/repository." / „Azure DevOps: Organisation/Projekt/Repository."
- [ ] **Step 2: Implement the form.** "Add account" offers three platforms. For Azure DevOps: an organisation field instead of host and login, no credential source, no `gh` path, the token help above, the refusal under the organisation field, the hint `accountTokenOtherOrganization` while the organisation of an account with a stored token is edited. Views hold no logic; what is shown comes from the controller and `DisplayText`.
- [ ] **Step 3: Mock data and previews**: an account `contoso` with project `My Project`, one Renovate row, one agent row with a failed status; previews "Add account, Azure DevOps", "Add account, Azure DevOps, refused organisation", "Accounts, Azure DevOps account selected", "Popover with an Azure DevOps account", "Diagnostics, three platforms".
- [ ] **Step 4: Run** `xcodegen generate` and `scripts/check.sh`. Expected: pass. Say in the report that no person has looked at the previews.
- [ ] **Step 5: Commit** `feat(app): add the Azure DevOps account form and texts`.

### Task 7: Diagnostics for an Azure DevOps account

**Files:**
- Modify: `App/Sources/Services/Diagnostics.swift`, `App/Sources/Localization/L10n.swift` and both string files
- Create: `AppTests/DiagnosticsTests+AzureDevOps.swift`

**Interfaces:**
- Consumes: `RefreshDiagnostics`, `RateLimitReporting` as they are.
- Produces: `L10n` keys `diagSecurityAzureDevOps`, `diagPermissionsAzureDevOps`, `diagBudgetNotReportedYet`.

- [ ] **Step 1: Write the failing tests**, modelled on `DiagnosticsTests+GitLab.swift`: no GitHub CLI row; the token line says keychain; the security line says the flag comes from the title and the label; the permission line says "Azure DevOps does not report what the token may do; use the scope Code (Read) only"; the budget line shows limit, remaining and reset when the adapter reports a status, and "No request budget reported yet." when it does not; "Requests: N for M repositories" appears; the copied text contains no token and, without the opt-in, no organisation, project or repository name.
- [ ] **Step 2: Implement.** Replace the two-way switch on `reportsAlertsAndRights` by a per-platform choice of keys where the wording differs; keep the property GitHub only.
- [ ] **Step 3: Run** `scripts/check.sh`. Expected: pass.
- [ ] **Step 4: Commit** `feat(app): explain an Azure DevOps account in Diagnostics`.

### Task 8: Documentation

**Files:**
- Create: `docs/adr/0024-azure-devops-adapter.md`; modify `docs/adr/README.md`
- Modify: `AGENTS.md`, `docs/SPEC.md`, `README.md`, `site/index.html`, `docs/TROUBLESHOOTING.md`, `docs/MANUAL-CHECKLIST.md`, `docs/AZURE-DEVOPS-REQUESTS.md`, `docs/adr/0022-gitlab-adapter.md` (one line: the extraction of shared client code is put off again, see 0024)

- [ ] **Step 1: ADR 0024**, in the form of ADR 0022: context; the owner's decisions of 2 December 2026 (cloud only, one account per organisation, approach A, CI from policy evaluations, start before the GitLab acceptance); the eighteen calls of the design as calls; what Task 2 found and any fallback the owner decided; the reworded rules; consequences (two requests per update pull request, a preview endpoint, no labels in the list if so, votes through a group not seen, a comment by another account than the creator not read).
- [ ] **Step 2: `AGENTS.md`**: the two hard boundaries reworded as the design's "Rules that change" says; the layout table gets the target and `docs/AZURE-DEVOPS-REQUESTS.md`; the working rule on verifying fields names the REST reference 7.1 for this adapter.
- [ ] **Step 3: `docs/SPEC.md`**: non-goal line, architecture table, M7 delivery 3 "Built (ADR 0024); accepted when the owner has run the section 'Azure DevOps' of the manual checklist", a section "Azure DevOps adapter" after the GitLab one with the mapping table.
- [ ] **Step 4: `README.md`, `site/index.html`**: name the third platform where the two are named. `docs/TROUBLESHOOTING.md`: a token for one organisation (global tokens are being retired by Microsoft), the scope, the sign-in page meaning a wrong token, the preview endpoint, three-part ignore entries, labels if Task 2 found none.
- [ ] **Step 5: `docs/MANUAL-CHECKLIST.md`**: a section "Azure DevOps (live mode)" with the items of the design's "Verification", written as the GitLab section is, including "Write no organisation name or token into a document."
- [ ] **Step 6: Run** `scripts/check.sh`. Expected: `All checks passed.`
- [ ] **Step 7: Commit** `docs: record the Azure DevOps adapter (ADR 0024)`. Do not run `scripts/release.sh`; the release is the owner's.
