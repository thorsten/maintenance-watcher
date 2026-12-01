# GitLab adapter (M7, delivery 2)

- Date: 1 December 2026
- Status: approved by the owner on 1 December 2026
- Milestone: M7, "more hosting platforms". M7 is cut into three deliveries, each with its own release:
  1. Several accounts, GitHub only (done, ADR 0021).
  2. **GitLab adapter, including self-hosted instances** (this document).
  3. Azure DevOps adapter (own design).

## Intent

The owner maintains at least fifteen projects on self-hosted GitLab, version 18. Community Edition and Enterprise Edition both occur, with and without approval rules. He reaches some projects through a group and some as a direct member of the project. A self-hosted Renovate opens the update merge requests there under its own bot user. He wants these merge requests in the same list and the same counter as his GitHub pull requests. Delivery 1 made the app hold several accounts; an account of the platform `gitlab` is stored today but not used. This delivery adds the adapter that reads such an account, and the few places in the app that still assume GitHub.

## Goals

- An account of the platform GitLab can be added, edited and removed in Settings like a GitHub account.
- A refresh lists every open update merge request in the projects the account is a member of, whether through a group, a subgroup or the project itself, and in the account's own namespace.
- The adapter works on Community Edition and on Enterprise Edition, with and without approval rules.
- Each merge request shows the same things as a GitHub pull request: packages and versions, update type, origin, draft, CI state, review state, conflicts, security flag, agent status.
- The counter counts a merge request while it is not a draft and the account's user has not approved it.
- Projects in nested groups (`group/subgroup/project`) work everywhere: list, grouping, ignore list, extra repositories, links.
- The Diagnostics panel explains a GitLab account as well as a GitHub account.

## Non-goals

- No Dependabot on GitLab (`dependabot-gitlab`). A merge request of it is shown only if a generic rule matches (label `dependencies`).
- No GitLab vulnerability reports. They need the Ultimate tier.
- No `glab` and no OAuth. The token comes from the keychain only.
- No own test run against gitlab.com. It should work as a host, but only the owner's instance is checked by hand.
- No instance behind a path prefix (`https://host/gitlab`), on a port other than 443, or without TLS.
- No shared GraphQL client for both adapters. What the clients share is extracted in delivery 3, when Azure DevOps shows the third shape.
- No setting for the Renovate bot's user name. The owner's Renovate uses the default branch prefix `renovate/`, which the core recognises.
- No filter on the server by author or label. The adapter reads all open merge requests of the member projects and filters them itself, as the GitHub adapter does.
- No Azure DevOps code.

## Anti-goals

- A write to GitLab. No mutation, no REST call, in no code path.
- A change in what a GitHub account shows or how its adapter works.
- GitLab knowledge in the core or the app beyond a `Platform` case and the account form.
- A token in a log, an error message, the settings file or the UI.

## Constraints

- The rules of `AGENTS.md` hold. Two of them are reworded by this delivery (see "Rules that change").
- `MaintenanceCore` and the new adapter target use Foundation only and build and pass their tests on Linux.
- No test touches the network, the keychain or a real token. Adapter tests run on fixtures and a stubbed `URLProtocol`, as the GitHub adapter's tests do.
- Every GraphQL field is checked against the schema before use. The owner's instance cannot be reached from the development machine; see "Verification".
- Everything read from GitLab is untrusted input.

## Approaches

Three ways to read GitLab were considered.

- **A. GraphQL with its own client in a new target `GitLabAdapter`.** The GitHub adapter is not touched. The rule "POST in exactly one place" becomes "one client per adapter target". Cost: about 200 lines of client logic (request slots, error mapping) exist twice.
- **B. One GraphQL client shared by both adapters.** One POST site stays. Cost: a rebuild of the tested GitHub path, and an abstraction drawn from two examples only; Azure DevOps has no GraphQL and would not fit it.
- **C. GitLab's REST API with GET only.** One call lists all open merge requests of the instance. Cost: pipeline state and approvals take one request per merge request, and the rule "requests leave the app through the GraphQL client" falls now instead of in delivery 3.

The owner chose **A**: the least risk for what works.

## Decisions of the owner

- The instances are self-hosted, GitLab 18. Community Edition and Enterprise Edition both occur, with and without approval rules.
- His account reaches projects both through groups and as a direct project member.
- Renovate with its own bot user opens the update merge requests, on branches with the default prefix `renovate/`.
- Whether an instance is at `https://<host>` on port 443 without a path prefix, he does not know yet (see call 1).
- Approach A.
- The outline in "Design" (scope, mapping, token from the keychain with `read_api`, what is left out) was shown to him as a proposal and accepted as a whole.

## Design

### Package

A new target `GitLabAdapter` in `Packages/MaintenanceCore`, a sibling of `GitHubAdapter`, with its own product and its own test target `GitLabAdapterTests` with fixtures. It depends on `MaintenanceCore` only. All knowledge about GitLab lives there. Its files mirror the GitHub adapter: the adapter, its GraphQL client, `Queries.swift`, the response types, the mapping.

`GitLabAdapter` conforms to `PlatformAdapter`, `OwnerDiscovering` and `DiagnosticsReporting`. Its `init` takes the host, a token provider, the classification rules, a `URLSession`, limits and a clock, as the GitHub adapter's does.

### Requests

- One endpoint: `POST https://<host>/api/graphql`, with the header `Authorization: Bearer <token>`.
- The client sends only the documents in the target's `Queries.swift`. A test proves that each of them is a query and none is a mutation or subscription, as `ReadOnlyTests` does for GitHub.
- At most a fixed number of requests are in flight at once (the GitHub adapter uses 6).
- The client never follows a redirect to another host and sends the token to the configured host only.
- Errors map to `AdapterError`: 401 and an empty or missing token to `.auth`; 403 to `.auth`; 429 to `.rateLimited`, with the reset time from `Retry-After` or `RateLimit-Reset` when present; no connection, timeout and TLS failure to `.network`; anything else to `.unexpected` with a text that contains no token and no response body.
- GraphQL errors that arrive together with data are collected as partial errors for Diagnostics, as for GitHub. GraphQL errors without data fail the refresh; a complexity error is named as such in the message.

### What a refresh reads

1. **The account.** `currentUser`: user name and display name.
2. **Projects.** The projects the account is a member of (`projects(membership: true)`). This covers membership of a group, of a subgroup and of a single project, and the account's personal projects. Projects the account can merely see, for example internal projects of other teams, are not read.
3. **Owners.** An owner is the first part of a project's full path: a top-level group, or the account's user name for its personal projects. With no owners given in the scope, the owners are those of all member projects, minus the excluded ones. `discoverOwners()` returns the same list, the user name first when it has projects, the rest sorted. A project counts under its top-level group also when the account is not a member of that group itself.
4. **Merge requests.** The open merge requests of every member project under an owner that is switched on, and of each extra repository. All pages are read. A merge request found twice is kept once.
5. **Filter.** Merge requests of archived projects and of forks (projects with a fork origin) are dropped unless the scope includes them. Then `OriginClassifier` decides from author, source branch, labels and title whether the merge request is a dependency update; the others are dropped before any detail is read.
6. **Details and comments.** For the remaining merge requests the adapter reads what the snapshot needs. For agent-prepared ones whose source and target project are the same, it also reads the notes; system notes are left out. Notes of a merge request from a fork are never read (as decided for GitHub in M6).

The number of requests grows with the number of member projects and their open merge requests, not with the size of the instance. Diagnostics shows both numbers and the request count, so a heavy account is visible. Whether steps 2, 4 and 6 are one query or several is left to the builder; GitLab limits the complexity of a query, and the GitHub adapter's two-step refresh (ADR 0013) is the model when one query is too heavy.

The schema of gitlab.com was read on 1 December 2026. It has every field this design relies on: `MergeRequest.iid`, `title`, `description`, `webUrl`, `author`, `sourceBranch`, `labels`, `createdAt`, `updatedAt`, `draft`, `headPipeline.status`, `approvedBy`, `approved`, `conflicts`, `detailedMergeStatus`, `notes`, `sourceProjectId`, `targetProjectId`, `reviewers.mergeRequestInteraction.reviewState`; `Project.fullPath`, `webUrl`, `archived`, `forkedFrom`, `mergeRequests`; `CurrentUser.username`, `name`; `Query.currentUser`, `project(fullPath:)`, `projects(membership:)`. gitlab.com runs Enterprise Edition in a newer version than 18; see "Verification".

### Mapping to the snapshot

| Snapshot | GitLab |
| --- | --- |
| `platform` | `.gitLab` |
| `repository.host` | the configured host |
| `repository.owner` | the project's namespace as a full path, for example `group/subgroup` |
| `repository.name` | the project's path (the last part of its full path) |
| `repository.webURL` | the project's `webUrl` |
| `number` | `iid`. It arrives as a string; a value that is not a positive integer drops the merge request |
| `title`, `body` | `title`, `description` |
| `webURL` | `webUrl` |
| `author` | the author's user name; empty for a deleted account |
| `headBranch` | `sourceBranch` |
| `labels` | the label titles |
| `isDraft` | `draft` |
| `ci` | from `headPipeline.status`, see below |
| `review` | see below |
| `mergeable` | `conflicts` true: `conflicting`; false: `clean`; while GitLab has not checked yet: `unknown` |
| `commitMessages` | empty. Only the Dependabot parser reads them |
| `hasLinkedSecurityAlert` | always false |
| `comments` | the notes, for agent-prepared merge requests from the project itself |

A merge request or project whose `webUrl` is not an `https` address on the configured host is dropped and counted as skipped, as for GitHub.

**CI.** `SUCCESS`: passing. `FAILED`: failing. `CREATED`, `WAITING_FOR_RESOURCE`, `PREPARING`, `WAITING_FOR_CALLBACK`, `PENDING`, `RUNNING`, `MANUAL`, `SCHEDULED`, `CANCELING`: pending. `CANCELED`, `SKIPPED`, no pipeline, and any value the adapter does not know: none.

**Review.** In this order:
1. The account's user name is among `approvedBy`: approved.
2. The account's user is a reviewer with the state `REQUESTED_CHANGES`: changes requested.
3. `approved` is false: review required. GitLab sets it to false while required approvals are missing; without approval rules it is true and this case never occurs.
4. Otherwise: none.

`approvalsLeft` is not used. As far as the author knows it exists in the Enterprise Edition only (not verified), and a query that names a missing field fails as a whole. `approved` and `approvedBy` must pass the edition check in "Verification" like every other field.

The counter rule of the core is unchanged: a merge request counts while it is not a draft and its review state is not approved.

**Security.** The core's rules apply as they are: the label `security`, or `[security]` in the title of a Renovate merge request. The adapter reports `securityAlertsReadable` as `nil` (nothing to read), and Diagnostics says for a GitLab account that the security flag comes from the title and the label only.

**Rate limit.** GitLab reports no budget in GraphQL. The adapter does not conform to `RateLimitReporting`; the scheduler therefore never stretches its interval for a GitLab account before a 429 arrives.

**Token rights.** GitLab does not say in GraphQL what a token may do. `tokenCanWrite` stays `nil`; the warning "token can also write" does not appear for a GitLab account.

### Nested groups

`RepositoryRef.owner` holds the full namespace path, so `fullName` is the project's full path and `PullRequestID` stays unique. What changes around it:

- Extra repositories of a GitLab account are full project paths with two or more parts. For a GitHub account the rule stays "exactly two parts".
- Owner and project paths go into a query as GraphQL variables, never into the query text. Before that they are checked against GitLab's path alphabet (letters, digits, `-`, `_`, `.`, with `/` between parts); an entry that fails is left out, as an invalid entry is today.
- Wherever the app or the core splits a repository's full name at a slash (ignore list entries, grouping, display), the split is at the last slash. The builder finds these places; each gets a test with a three-part path.

### App

- `Platform` gets used for `.gitLab`: `AppSettings.Account.knownPlatform` knows `gitlab`. An account stored by delivery 1 with that platform becomes usable without a migration.
- The place that builds an adapter per account builds a `GitLabAdapter` for a GitLab account.
- Credentials: a GitLab account uses the token from the keychain only. `gh` is never started for it, whatever `credentialSource` says. The keychain entry is named as delivery 1 defined (`<id>|gitlab|<host>`); the legacy entry is not read for it (already so).
- "Add account" asks for the platform: GitHub or GitLab. The platform of an existing account can be changed in its form; that drops its list and its token, as a host change does today.
- The form of a GitLab account shows host, login (optional, a label that tells two accounts on one host apart), the token field, the owner switches and the extra repositories. It does not show the credential source or the `gh` path. The help text under the token field names the scope `read_api`. The default host of a new GitLab account is empty.
- "Test connection" and the Diagnostics checks work through the adapter protocols and need no GitLab knowledge in the app. Lines that do not apply to GitLab (token scopes, `gh`, security alerts) are left out or reworded for a GitLab account.
- The mock data gets a GitLab account with a project in a nested group, and every UI state that differs for GitLab gets a preview: the account form, the Diagnostics block, a list row with a three-part path.
- Every new text has an `L10n` key in English and German.

### Rules that change

- `AGENTS.md`, "the app never writes": "GraphQL reads use POST; that method is set in exactly one place per adapter target, its GraphQL client, which sends only the query documents in that target's `Queries.swift`."
- `AGENTS.md`, "requests leave the app": "through the adapters' GraphQL clients and Sparkle".
- `scripts/check-read-only.sh` checks both clients the same way: no `httpMethod` or `"POST"` outside them, exactly one `httpMethod` in each, no mutation in either `Queries.swift`.
- The repository map in `AGENTS.md` gets the new target.

### Errors and edge cases

- The instance uses a certificate the Mac does not trust: `.network`. The app never weakens certificate checks; the certificate authority belongs into the system keychain. Troubleshooting says so.
- The token has expired or lacks `read_api`: `.auth`, with the existing text.
- An extra repository was removed or the account lost access: GitLab answers `null` for it. The refresh goes on; Diagnostics names it as not readable.
- The account is a member of no project: an empty list, no error.
- A host with a port or a path is entered: the form refuses it with a text that says so; it is not silently cut.
- An instance older than the fields used: GitLab answers with a GraphQL error that names the field. The refresh fails with `.unexpected` and that field name; Troubleshooting names the minimum version.
- A Renovate onboarding merge request (`renovate/configure`) is not shown (core rule, ADR 0012).
- The bot user itself is configured as the account: it never approves, so everything counts. No special case.

## Verification

- Every field and argument used must exist in GitLab 18.0 Community Edition, the lowest version and edition supported. The reference documentation does not tell the editions apart, so the check is made in GitLab's public source at the tag of 18.0: a field defined only under `ee/` is not used. If the reviewer state (`reviewers.mergeRequestInteraction.reviewState`) fails this check, "changes requested" is dropped for GitLab and the ADR says so.
- gitlab.com's schema of today is not proof: it is newer and Enterprise Edition.
- `docs/GITLAB-QUERIES.md` records every query, as `docs/GITHUB-QUERIES.md` does.
- Fixtures are written from the schema and marked as such; they are replaced by recorded answers when the owner provides them. A recorded answer is checked for tokens and private names before it is committed.
- `docs/MANUAL-CHECKLIST.md` gets a section "GitLab" that the owner runs on his instance before the release: add the account, test the connection, compare the list with the instance on a Community Edition and an Enterprise Edition instance where he has both (a project reached through a group and one reached directly, a Renovate merge request, a draft, a failed pipeline, a conflict, an approved one, a project in a subgroup), open a link, remove the account.

## Testing

Test-first for everything in the package.

- Mapping: each row of the table, each CI value, each review case in its order, the `iid` that is no number, the foreign `webUrl`.
- Refresh: owners derived from member projects and excluded, subgroups, a project reached without its group, the own namespace, extra repositories, the duplicate, paging, forks and archived projects, the early origin filter, notes read only for agent merge requests from the project itself, system notes left out.
- Client: each error mapping, partial errors, no token in any error text, the request limit, the token sent to the configured host only.
- Read-only: every document is a query.
- App: the platform choice on adding, the form of a GitLab account, the keychain-only credential path (`gh` is not started), three-part paths in extra repositories and the ignore list, the adapter built for the platform.
- The Linux container check runs after every task that touches `Packages`.

## Documentation

- ADR 0022: the GitLab adapter, its own client, the reworded rules, the mapping decisions, what is left out.
- `docs/SPEC.md`: M7 delivery 2, the GitLab mapping, nested groups.
- `AGENTS.md`, `README.md`, `docs/TROUBLESHOOTING.md` (token and scope, certificate, minimum version, no rate limit report), `docs/MANUAL-CHECKLIST.md`, `docs/GITLAB-QUERIES.md`.

## Left to the builder

- One query or two per refresh, page sizes and batch sizes, within GitLab's complexity limit.
- Whether the restriction to the owners that are switched on happens in the query or after it.
- The names and the cut of files and types inside the new target.
- How the account form switches its fields by platform.
- Whether the test stub `StubURLProtocol` is shared between the two adapter test targets or copied.

## Calls made by the author, not decided by the owner

1. HTTPS on port 443 without a path prefix only. The owner does not know yet whether his instances fit. If one does not, the form says so on the first try, and support for a port or a prefix is a change of its own (host check, link policy, keychain name, pull request id).
2. The lowest supported version is GitLab 18.0, Community Edition.
3. CI mapping: `MANUAL` and `SCHEDULED` count as pending; `CANCELED` and `SKIPPED` as none, not as failing.
4. Review: "changes requested" comes from the account's own reviewer state; "review required" from `approved` being false.
5. A 403 is reported as an authentication error.
6. The platform of an existing account can be changed; that drops its list and token.
7. No rate limit report for GitLab, so no early stretching of the interval.
8. Fixtures are written from the schema until the owner provides recorded answers.
9. Dependabot commit messages are not read for GitLab.
10. Projects are found through membership, not through groups; an owner switch is the first part of the project path.
11. All open merge requests of the member projects are read and filtered in the app. An account with thousands of them costs tens of requests per refresh; Diagnostics shows it, nothing limits it.
