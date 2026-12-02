# Azure DevOps adapter (M7, delivery 3)

- Date: 2 December 2026
- Status: approved by the owner on 2 December 2026
- Milestone: M7, "more hosting platforms". M7 is cut into three deliveries, each with its own release:
  1. Several accounts, GitHub only (done, ADR 0021).
  2. GitLab adapter (built, ADR 0022; the owner's acceptance run is still open).
  3. **Azure DevOps adapter** (this document).

## Intent

The owner works in several Azure DevOps organisations that lie in different tenants. All of them are in the cloud (`dev.azure.com`). As on his GitLab instances, a self-hosted Renovate opens the update pull requests there. He wants them in the same list and the same counter as his GitHub and GitLab pull requests. The app already holds any number of accounts and has the `Platform` case `azureDevOps`; this delivery adds the adapter that reads such an account, and the places in the app that still know two platforms only.

The owner decided on 2 December 2026 to start this delivery before he has run the GitLab section of the manual checklist. That sets aside the working rule "do not start a milestone before the previous one passes its checks" for this one case; the ADR records it.

## Goals

- An Azure DevOps account, one per organisation, can be added, edited and removed in Settings like any other account. Several of them exist side by side.
- A refresh lists every open update pull request in the repositories of the organisation that the token can read.
- Each pull request shows the same things as on the other platforms: packages and versions, update type, origin, draft, CI state, review state, conflicts, security flag, agent status.
- The counter counts a pull request while it is not a draft and the account's user has not approved it.
- Project and repository names with spaces and other characters that Azure DevOps allows work everywhere: list, grouping, ignore list, extra repositories, links.
- The Diagnostics panel explains an Azure DevOps account as well as the others.

## Non-goals

- No Azure DevOps Server (self-hosted) and no old `<organisation>.visualstudio.com` addresses. The host is `dev.azure.com`, nothing else.
- No Microsoft Entra sign-in, no OAuth, no `az`. The token is a personal access token from the keychain.
- No TFVC repositories. Git only.
- No Dependabot on Azure DevOps. A pull request of such a tool is shown only if a generic rule of the core matches.
- No Advanced Security alerts. The security flag comes from the core's rules (label, title).
- No shared HTTP layer for the three adapters. What the clients share is extracted in a change of its own, after the GitLab acceptance (this moves the note in ADR 0022 once more).
- No build results read from the Build API. That would need a second right on the token.
- No server-side filter by author or label.

## Anti-goals

- A write to Azure DevOps. No POST, PUT, PATCH or DELETE, in no code path. The new client cannot send one.
- A change in what a GitHub or GitLab account shows or how its adapter works.
- Azure DevOps knowledge in the core or the app beyond the `Platform` case and the account form.
- A token in a log, an error message, the settings file or the UI.
- A token with more rights than "Code (Read)" being asked for anywhere in the app or its documents, unless the owner decides so after the identity check in "Verification".

## Constraints

- The rules of `AGENTS.md` hold. Two of them are reworded by this delivery (see "Rules that change").
- `MaintenanceCore` and the new adapter target use Foundation only and build and pass their tests on Linux.
- No test touches the network, the keychain or a real token. Adapter tests run on fixtures and a stubbed `URLProtocol`, as the other adapters' tests do.
- Every endpoint, parameter and field is checked against Microsoft's REST reference, version 7.1, before use, and recorded in `docs/AZURE-DEVOPS-REQUESTS.md`.
- No organisation is reachable from the development machine. See "Verification".
- Everything read from Azure DevOps is untrusted input.

## Approaches

**The client and the read-only rule.**

- **A. An own REST client in a new target `AzureDevOpsAdapter`, GET only.** The client never sets an HTTP method, so every request is a GET. The other two adapters are not touched. The rule "requests leave through the GraphQL clients" becomes "through the one client of each adapter". Cost: client logic (request slots, error mapping) exists a third time.
- **B. Extract a shared HTTP layer from the two existing clients first, then build Azure DevOps on it.** Less duplicated code. Cost: two tested paths are rebuilt while the GitLab acceptance is still open.

**Where the CI state comes from.**

- **1. Policy evaluations, one request per update pull request.** Shows what the pull request page shows: the build validation is running, has passed or has failed. Needs "Code (Read)" only. Cost: one request per update pull request, and the endpoint is labelled `7.1-preview.1`.
- **2. Builds per project from the Build API.** A stable endpoint, one request per project. Cost: the token also needs "Build (Read)", and builds must be matched to pull requests.
- **3. Pull request statuses.** As far as the author knows they hold what external services post, not the build validation of Azure Pipelines (not verified). Dropped.

The owner chose **A** and **1** on 2 December 2026: REST with GET only as the new rule, and "Code (Read)" as the only right of the token.

## Decisions of the owner

- All organisations are in the cloud. Azure DevOps Server is a non-goal.
- Several organisations in several tenants.
- "Similar to GitLab": the author read this as a self-hosted Renovate on branches with the default prefix `renovate/`, and one account per organisation with its own token. The owner did not object to this reading when it was played back.
- Approach A and CI source 1.
- This delivery starts before the GitLab acceptance run.

## Design

### Package

A new target `AzureDevOpsAdapter` in `Packages/MaintenanceCore`, a sibling of the two adapters, with its own product and its own test target `AzureDevOpsAdapterTests` with fixtures. It depends on `MaintenanceCore` only. All knowledge about Azure DevOps lives there. Its files mirror the other adapters where that fits: the adapter, its client, the endpoints, the response types, the mapping.

`AzureDevOpsAdapter` conforms to `PlatformAdapter`, `OwnerDiscovering`, `DiagnosticsReporting` and `RateLimitReporting`. Its `init` takes the organisation, a token provider, the classification rules, a `URLSession`, limits and a clock, as the other adapters' do. The host is fixed inside the target.

### Requests

- Base address: `https://dev.azure.com/<organisation>/`. Every request is a GET with `api-version` in the query.
- Authentication: the header `Authorization: Basic <base64 of ":" + token>`, the documented way to send a personal access token.
- The client has **no way to set an HTTP method or a body**. Its only entry point takes an endpoint value from `Endpoints.swift` (path parts and query items) and builds the URL itself. Path parts are percent-encoded one by one, so a name with a space, a slash or a `%` cannot change the path.
- The organisation name is checked before it goes into a URL: letters, digits and hyphens, not starting or ending with a hyphen, at most 50 characters. Anything else is refused in the form and again in the adapter.
- At most a fixed number of requests are in flight at once (the other adapters use 6).
- The client never follows a redirect to another host and sends the token to `dev.azure.com` only. Azure DevOps answers a missing or wrong token with a redirect or a 203 with an HTML sign-in page; both are `.auth`, as is any answer that is not JSON where JSON was expected with a status of 203, 302 or 401.
- Requests handle no cookies, as decided for GitLab: all accounts share one session, and here several accounts share one host.
- Errors map to `AdapterError`: 401, 203, a sign-in redirect and an empty token to `.auth`; 403 to `.auth`; 429 to `.rateLimited` with the reset time from `Retry-After` or `X-RateLimit-Reset` when plausible (the rule of ADR 0022: finite, not in the past, at most one hour, otherwise 60 seconds); no connection, timeout and TLS failure to `.network`; a 404 for the organisation itself to `.unexpected` with a text that names the organisation as not found; anything else to `.unexpected` with a text that contains no token and no response body.
- A request for one project or one pull request that fails with 403 or 404 does not fail the refresh. It is collected as a partial error for Diagnostics.

### What a refresh reads

1. **The account.** The identity of the token's user: its id and display name. The id is what reviewer votes are matched against. The endpoint is `_apis/connectionData`; see "Verification" for what happens if it does not answer for a token with "Code (Read)".
2. **Repositories.** `GET _apis/git/repositories` without a project: all Git repositories of the organisation the token can read, each with its project, `isFork`, `isDisabled` and `webUrl`. This one request gives the projects too, so the token needs no right to list projects.
3. **Owners.** An owner is a project. With no owners given in the scope, the owners are all projects that have at least one repository, minus the excluded ones. `discoverOwners()` returns the project names, sorted.
4. **Pull requests.** For every project that is switched on, and for the project of each extra repository: `GET <project>/_apis/git/pullrequests` with `searchCriteria.status=active`, paged with `$top` and `$skip` until a page is not full. A pull request found twice is kept once.
5. **Filter.** Pull requests of disabled repositories and of forks (`isFork`) are dropped unless the scope includes archived repositories or forks. A disabled repository is what "archived" means here. Then `OriginClassifier` decides from author, source branch, labels and title whether the pull request is a dependency update; the others are dropped before any detail is read.
6. **Details.** For each remaining pull request, two requests:
   - the pull request itself, because the list cuts the description at 400 characters and the Renovate parser reads the package table from it;
   - its policy evaluations, for CI and "review required".
7. **Comments.** For agent-prepared pull requests whose source is not a fork (`forkSource` is absent or names the target repository), the threads. System comments and deleted comments are left out. Threads of a pull request from a fork are never read (as decided in ADR 0020).

The number of requests is 2 + projects (more with paging) + 2 for each update pull request + 1 for each agent pull request. Diagnostics shows the counts and the request count, and `repositoriesRead` is set as the GitLab adapter does.

### Mapping to the snapshot

| Snapshot | Azure DevOps |
| --- | --- |
| `platform` | `.azureDevOps` |
| `repository.host` | `dev.azure.com` |
| `repository.owner` | `<organisation>/<project name>` |
| `repository.name` | the repository's name |
| `repository.webURL` | the repository's `webUrl` |
| `number` | `pullRequestId` |
| `title`, `body` | `title`, and `description` from the detail request |
| `webURL` | built by the adapter: `https://dev.azure.com/<organisation>/<project>/_git/<repository>/pullrequest/<id>`, each part percent-encoded |
| `author` | `createdBy.displayName`; empty when missing |
| `headBranch` | `sourceRefName` without the prefix `refs/heads/` |
| `labels` | the label names, from the detail request; from the list for the early filter when the list carries them |
| `isDraft` | `isDraft` |
| `ci` | from the policy evaluations, see below |
| `review` | see below |
| `mergeable` | `mergeStatus` `conflicts`: conflicting; `succeeded`: clean; anything else: unknown |
| `commitMessages` | empty. Only the Dependabot parser reads them |
| `hasLinkedSecurityAlert` | always false |
| `comments` | the text comments of the threads that the pull request's creator wrote, for agent-prepared pull requests not from a fork; see "Whose comment counts" |

The organisation is part of the owner so that a pull request's id stays unique when two accounts on the one host `dev.azure.com` read organisations that both have a project and repository of the same name. `fullName` is therefore `organisation/project/repository`, three parts, as a GitLab project in a subgroup.

A repository whose `webUrl` is not an `https` address on `dev.azure.com` under the account's organisation is dropped and counted as skipped, as on the other platforms.

**Whose comment counts.** The core accepts a status comment only when the comment's author equals the pull request's author as a string (ADR 0020), so that nobody else can fold pull requests out of the list. A display name is not unique and can be changed, so the adapter does the comparison itself, by identity id: only comments whose author id equals `createdBy.id` are passed on, and each of them carries the snapshot's `author` string as its author. A comment by anyone else never reaches the core. A pull request without a creator id gets no comments.

**Author and Renovate.** `OriginClassifier` recognises Renovate by the branch prefix `renovate/`, by a bot author named `renovate`, or by a name in the settings' Renovate accounts. On Azure DevOps the author is a display name, not a login; the branch prefix is what the owner's setup relies on. Nothing in the core changes.

**CI.** From the policy evaluation records whose policy type is a build validation or a status check. Any record `rejected` or `broken`: failing. Otherwise any `queued` or `running`: pending. Otherwise at least one `approved`: passing. No such record, only `notApplicable`, or a failed evaluations request: none. Optional (non-blocking) policies count like required ones. The policy types are recognised by their type id; the ids are taken from Microsoft's documentation by the builder, not from memory, and recorded in `docs/AZURE-DEVOPS-REQUESTS.md`.

**Review.** In this order:
1. The account's identity id is among `reviewers` with a vote of 10 (approved) or 5 (approved with suggestions): approved.
2. The same with a vote of -5 (waiting for author) or -10 (rejected): changes requested.
3. A policy evaluation of the type "minimum number of reviewers" or "required reviewers" is not `approved` (and not `notApplicable`): review required.
4. Otherwise: none.

A vote the account cast through a group (`votedFor`) is not looked at. The counter rule of the core is unchanged.

**Security.** The core's rules as they are: the label `security`, or `[security]` in a Renovate title. `securityAlertsReadable` is `nil`.

**Rate limit.** Azure DevOps sends `X-RateLimit-Limit`, `X-RateLimit-Remaining` and `X-RateLimit-Reset` once a client comes near its budget, and `Retry-After` when it should wait. The adapter keeps the latest values and reports them through `RateLimitReporting`; while no such header has arrived it reports nothing, and the scheduler does not stretch. The adapter never waits. A `Retry-After` on a successful answer is kept as the reset time of the reported status (remaining 0), so that the scheduler stretches the next interval; the running refresh goes on. A 429 ends the refresh with `.rateLimited`, as on the other platforms. `AccountRefresh` in the core is not changed.

**Token rights.** Azure DevOps does not say what a token may do. `tokenCanWrite` stays `nil`.

### Names with spaces and slashes

Azure DevOps allows spaces and many other characters in project and repository names, though not a slash in a project name. What follows:

- An extra repository of an Azure DevOps account is entered as `project/repository`, without the organisation. It is split at the first slash: the project is before it, the repository name after it. Both parts must be non-empty; no alphabet is enforced beyond the absence of control characters, because every part is percent-encoded where it is used.
- Wherever the app or the core splits a full name, it already splits at the last slash (ADR 0022). The builder checks each of these places with `organisation/My Project/my repo` and adds a test.
- The ignore list is global and compares the repository's full name. For this platform that is the three-part form `organisation/project/repository`, which is also what "Ignore Repository" on a row writes. A hand-typed entry must have that form; the field's help text gets a line that says so. The core's `IgnoreList` is not changed.
- Owner switches hold project names as Azure DevOps gives them.

### App

- `AppSettings.Account.platforms` gets `.azureDevOps`. It is stored as `azuredevops`. An entry with the platform `azure`, which tests and previews use as an unknown platform today, stays unknown.
- The place that builds an adapter per account builds an `AzureDevOpsAdapter` for such an account.
- **The organisation is the account's `login`.** The account model is not changed: `host` is always `dev.azure.com` for this platform, and `login` holds the organisation. Identity (platform, host, login), the duplicate check and the display name `dev.azure.com (organisation)` then work as they are. For this platform the login is required and checked by the organisation rule above.
- Credentials: the token from the keychain only. `gh` is never started for it. The keychain entry follows the existing scheme (`<id>|azuredevops|dev.azure.com`).
- "Add account" offers GitHub, GitLab and Azure DevOps. For Azure DevOps the form asks for the organisation and shows no host field, no credential source and no `gh` path. An address pasted into the field (`https://dev.azure.com/contoso` or `contoso.visualstudio.com`) is refused with a text that says to enter the organisation's name only. Changing the platform of an existing account makes its token unreachable and drops its list, as today. Changing the organisation drops the list (the cache is keyed by the account's identity) and **keeps the token**, as a changed login does today: the keychain entry is keyed by id, platform and host, the host stays `dev.azure.com`, and a token that is not valid for the new organisation shows up as an authentication error on the next refresh. The form's hint for this platform says to enter a token for the new organisation when the old one does not fit. "Save Token" stays enabled while only the organisation is edited.
- The help text under the token field says: a personal access token for this organisation with the scope "Code (Read)" and nothing else.
- The owner switches are labelled as projects for this platform; the extra repositories as `project/repository`.
- Links: a pull request's link is opened only when it is on `dev.azure.com` and its path starts with the organisation of a configured account. The existing rule compares hosts only; for this platform the organisation is compared too, so that a comment or a crafted answer cannot send the user to another organisation's page under the trusted host.
- "Test Connection" and the Diagnostics checks work through the adapter protocols. Lines that do not apply (token scopes, `gh`, security alerts) are left out or reworded for this platform, as was done for GitLab. `reportsAlertsAndRights` stays GitHub only; the budget line is shown when the adapter has a value.
- The mock data gets an Azure DevOps account with a project whose name has a space, and every UI state that differs gets a preview: the add sheet, the account form, the Diagnostics block, a list row.
- Every new text has an `L10n` key in English and German.

### Rules that change

- `AGENTS.md`, "the app never writes": GraphQL reads use POST, set in exactly one place per GraphQL adapter target. **The Azure DevOps client sets no HTTP method and sends no body; it can only send a GET.**
- `AGENTS.md`, "requests leave the app": through the one client of each adapter target, and Sparkle.
- `scripts/check-read-only.sh`: the Azure DevOps client is a third place that may send a request. Inside the whole `AzureDevOpsAdapter` target the strings `httpMethod`, `httpBody`, `"POST"` and an upload call must not occur at all. The existing checks for the other two clients stay as they are.
- `ReadOnlyTests` of the new target: every request the adapter sends in a full refresh against the fake server has the method GET and no body.
- The repository map in `AGENTS.md` gets the new target and `docs/AZURE-DEVOPS-REQUESTS.md`.
- `docs/SPEC.md`: M7 delivery 3, the non-goal line, the architecture table.

### Errors and edge cases

- The token has expired, was revoked or is for another organisation: `.auth`, with the text that tells the user to save a token in Settings.
- The organisation does not exist or was renamed: the message names it as not found.
- The token cannot read one project: that project is a partial error; the others are listed.
- An organisation with no Git repository, or none the token can read: an empty list, no error.
- An extra repository that does not exist or cannot be read: named in Diagnostics as not readable; the refresh goes on.
- A pull request disappears between the list and the detail request (404): it is left out, not an error.
- The evaluations request fails for one pull request: CI is none and review comes from the votes only; counted as a partial error.
- A Renovate onboarding pull request (`renovate/configure`) is not shown (core rule, ADR 0012).
- Microsoft retires personal access tokens that are valid for all organisations ("global" tokens). A token for one organisation is not affected. Troubleshooting says to create the token for the single organisation.

## Verification

- The author could reach no organisation. The REST reference (version 7.1) was read on 2 December 2026 for: the pull request list by project, the repository list, the thread list, the label list, the policy evaluations and the rate limit headers. Not yet read: the single pull request, `_apis/connectionData`, the policy type ids. The builder reads them before use.
- Three things only the owner's organisation can show. This is the first task of the plan and a hard stop: package scaffold, client and read-only check may be built before it, the mapping, `checkAuth` and the app wiring not. Before the mapping is built, the owner runs three GET requests with his own token in his own terminal (the plan gives the commands; the token never enters the conversation, a file or a log) and reports status code and shape:
  1. Does `_apis/connectionData` answer for a token with "Code (Read)" only, and with which field for the user's id? If not, the work stops there: without the user's id nothing is ever "approved", the counter never falls, and `checkAuth` and "Test Connection" have nothing to show. The owner then decides the fallback, and only with his decision in the ADR may a second read right be asked for (see the anti-goals).
  2. Does the pull request list carry `labels`? If not, a pull request that is an update only by its label is not found; the checklist and Troubleshooting say so.
  3. Do the policy evaluations answer with "Code (Read)", and what do the records of a build validation look like?
- Fixtures are written from the reference and marked as such until the owner provides recorded answers. A recorded answer is checked for tokens, names, e-mail addresses and ids before it is committed.
- `docs/MANUAL-CHECKLIST.md` gets a section "Azure DevOps" that the owner runs before the release: add two accounts for two organisations, test the connection, compare the list with each organisation (a Renovate pull request, a draft, a failed build validation, a running one, a conflict, one he approved, a project with a space in its name), open a link, switch a project off, ignore a repository, run Diagnostics, remove an account, try a wrong token and an address in the organisation field.

## Testing

Test-first for everything in the package.

- Mapping: each row of the table, each CI case in its order, each review case in its order, each `mergeStatus`, the branch prefix, the built link with a space and a `%` in a name.
- Refresh: projects derived from repositories and excluded, extra repositories, the duplicate, paging, forks and disabled repositories, the early origin filter, details read only for update pull requests, threads read only for agent pull requests not from a fork, system and deleted comments left out, a project that answers 403, a pull request that answers 404.
- Client: each error mapping, the sign-in page as `.auth`, no token in any error text, the request limit, the token sent to `dev.azure.com` only, no redirect followed to another host, percent-encoding of each path part, the rate limit headers.
- Read-only: every request of a full refresh is a GET without a body.
- App: the platform choice on adding, the form (organisation required, an address refused), the keychain-only credential path, `project/repository` with a space in extra repositories, `organisation/project/repository` with a space in the ignore list, the adapter built for the platform, the link rule with the organisation.
- `scripts/check-read-only.sh`: its own test proves that a `httpMethod` added to the new target fails the check.
- The Linux container check runs after every task that touches `Packages`.

## Documentation

- ADR 0024: the Azure DevOps adapter, REST with GET only, the reworded rules, the mapping decisions, the organisation as login, what is left out, the start before the GitLab acceptance.
- `docs/AZURE-DEVOPS-REQUESTS.md`: every endpoint with its parameters, the fields read, and the day it was checked.
- `docs/SPEC.md`, `AGENTS.md`, `README.md`, the project site (it names the platforms), `docs/TROUBLESHOOTING.md` (token for one organisation, scope, the preview endpoint, labels), `docs/MANUAL-CHECKLIST.md`.

## Left to the builder

- Page sizes and how many detail requests run at once, within the request limit.
- The names and the cut of files and types inside the new target.
- How the account form switches its fields by platform.
- Whether the test stub `StubURLProtocol` is shared or copied.
- Whether the single pull request is read by repository or by project-level id, whichever the reference documents with full description and labels.

## Calls made by the author, not decided by the owner

1. The organisation is stored in the account's `login`; the account model gets no new field.
2. `repository.owner` is `organisation/project`, so the list shows three-part names.
3. Discovery goes through the repository list, so the token needs no right to list projects.
4. A disabled repository is treated as archived.
5. Two detail requests per update pull request (full description, policy evaluations). An organisation with a hundred open update pull requests costs about two hundred requests per refresh.
6. CI: build validations and status checks, optional ones included; `queued` counts as pending.
7. Review: a vote of 5 counts as approved, -5 as changes requested; "review required" comes from the reviewer policies; votes through a group are not looked at.
8. Labels come from the detail request; the early filter uses the list's labels when it has them.
9. A 403 and the sign-in page are reported as an authentication error.
10. The link rule compares the organisation as well as the host.
11. The rate limit headers are reported, so the scheduler can stretch its interval as for GitHub.
12. The extraction of what the three clients share is put off to a change of its own.
13. Fixtures are written from the reference until the owner provides recorded answers.
14. Status comments are matched by the creator's identity id inside the adapter, not by display name.
15. An organisation change keeps the token; a platform change does not.
16. The adapter never waits on `Retry-After`; it reports it and lets the scheduler stretch.
17. An ignore list entry for this platform is `organisation/project/repository`.
18. `updatedAt` is the pull request's `creationDate`; Azure DevOps gives no time of the last change in the list.
