# 0024: Azure DevOps adapter (M7, delivery 3)

- Status: accepted (owner decisions of 2 December 2026 marked as such; the calls the author made are named as calls). **Built from Microsoft's REST reference only; accepted when the owner has run the section "Azure DevOps (live mode)" of the manual checklist.**
- Changes the rules "the app never writes" and "requests leave the app" in `AGENTS.md`, the specification's non-goal line and architecture table, and M7.
- Design: [docs/superpowers/specs/2026-12-02-azure-devops-adapter-design.md](../superpowers/specs/2026-12-02-azure-devops-adapter-design.md). Where the two differ, this record is the truth.
- Builds on ADR 0021 (several accounts) and ADR 0022 (GitLab adapter). This record moves the note in ADR 0022 about shared client code once more.

## Context

The owner works in several Azure DevOps organisations that lie in different tenants. All of them are in the cloud (`dev.azure.com`). As on his GitLab instances, a self-hosted Renovate opens the update pull requests there. He wants them in the same list and the same counter as his GitHub and GitLab pull requests. Delivery 1 stored an account of the platform `azuredevops` but did not use it. Azure DevOps has no GraphQL, so the rule that requests leave through GraphQL clients no longer fits.

## Decision

**Owner decisions of 2 December 2026**

- **Cloud only.** Azure DevOps Server (self-hosted) and the old `<organisation>.visualstudio.com` addresses are non-goals. The host is `dev.azure.com`. Several organisations in several tenants are supported, one account per organisation, each with its own token.
- **Approach A: an own REST client in an own target, GET only.** `AzureDevOpsAdapter` is a sibling of the two other adapters in `Packages/MaintenanceCore`. It depends on `MaintenanceCore` only, and the other two adapters are not touched.
  - Not B, a shared HTTP layer extracted from the two existing clients first: it rebuilds two tested paths while the GitLab acceptance run is still open.
- **CI from policy evaluations, "Code (Read)" as the only scope.** One request per update pull request shows what the pull request page shows. Not the Build API (a second right on the token) and not pull request statuses (as far as the author knows they hold what external services post, not the build validation of Azure Pipelines; not verified).
- **This delivery started before the GitLab acceptance.** The owner decided to start before he has run the section "GitLab (live mode)" of the manual checklist. That sets aside the working rule "one milestone at a time" for this one case. It does not change the rule for later ones.
- **The five owner checks were not run.** The owner could not run the checks (a to e, below) against a real organisation. He lifted the hard stop of the plan and decided to build against Microsoft's documentation, with the open points as unconfirmed assumptions, and at first to make no release before his checks. On 2 December 2026, after the build, he changed that: he can test Azure DevOps only with a released app, so the release that first contains the adapter comes before the checks, and the adapter ships as not yet checked against a real organisation (the README and Troubleshooting say so). The commands are in `scripts/azure-devops-owner-checks.sh`; the answers are to be recorded in [docs/AZURE-DEVOPS-REQUESTS.md](../AZURE-DEVOPS-REQUESTS.md). One run with placeholder entries, on 2 December 2026, answered `302` with `text/html` to every request; it does not tell whether the token or the placeholder organisation caused it.
- **The four open questions of the specification** were resolved by the owner; the answers are in `docs/SPEC.md`.

**Unconfirmed assumptions**

**Nothing here was run against a real Azure DevOps during the build.** On 2 December 2026 the owner ran the section "Azure DevOps (live mode)" of the manual checklist with v0.8.0 and reported that everything passed; the points below are kept as they were written, with what his run settled noted at point 1. Still open after it: the type id of a status check (point 3). The adapter was built from Microsoft's REST reference, version 7.1, and its fixtures are written from that reference. Each point below is unconfirmed, is marked so in the code where it is used and in `docs/AZURE-DEVOPS-REQUESTS.md`, and is an item of the manual checklist, which is the acceptance.

1. **Identity** (confirmed on 2 December 2026 by the owner's Test Connection with v0.8.0 and a token with "Code (Read)" only; on the same day he reported that the checks (b) to (e) work in the app too, so points 2, 4 and 5 and the build validation of point 3 hold in his organisation; the type id of a status check, and points 6 and 7, are still open). `GET _apis/connectionData?api-version=7.1-preview.1` answers for a token with "Code (Read)" only; the user's id is `authenticatedUser.id` (required) and the display name `authenticatedUser.providerDisplayName` (optional). The reference has no page for this call; the version comes from a third-party report. Check (a). If it does not answer, nothing is ever "approved" and `checkAuth` has nothing to show; then the owner decides the fallback, and only with his decision in a new record may a second read right be asked for.
2. **Labels in the list.** The pull request list may carry `labels` or not. They are decoded as optional. Without them, a pull request that is an update by its label alone is not found by the early filter. Check (b).
3. **Policy type ids.** The id of the status check policy is on no page read. `PolicyTypes.status` is empty, so a status check does not count for CI until its id is known. Build validation is `0609b952-1397-4640-95ec-e00a01b2c241`; the reviewer policies are "Minimum approval count" (`fa4e907d-c16b-4a4c-9dfa-4906e5d171dd`) and "Required reviewers" (`fd2167ab-b0be-447a-8ec8-39368250530e`), matched by id without case. The ids come from a sample response in the reference, not from prose. The policy evaluations call is a preview (`7.1-preview.1`) and has no sample response, so the record of a build validation is unseen. Check (c).
4. **Repository list fields.** `isFork`, `isDisabled` and `webUrl` are optional in the adapter, because the reference's sample answer lacks them. A missing `isFork` or `isDisabled` means false. Check (d).
5. **The single pull request** (`GET <project>/_apis/git/repositories/<repositoryId>/pullrequests/<id>?api-version=7.1`) carries the full description and the labels. The page has no sample. Check (e).
6. **Rejected token.** A request that is not accepted may answer a redirect to an HTML page (seen once, with placeholders) or a 203. The client maps every 3xx, 203 and 401 to an authentication error. A wrong token against a real organisation is a checklist item.
7. **The label "Code (Read)"** in Azure DevOps' token form is the owner's wording; no page read maps it to the scope `vso.code` that every endpoint lists.

**Calls of the author** (not decided by the owner; these eighteen are the design's, in its order, as built)

1. The organisation is stored in the account's `login`. The account model gets no new field; `host` is always `dev.azure.com`. The organisation name is checked (letters, digits and hyphens, no hyphen first or last, at most 50 characters) in the form and again in the adapter.
2. `repository.owner` is `<organisation>/<project>`, so `fullName` has three parts: `organisation/project/repository`. The organisation is part of it so that two accounts on the one host stay apart.
3. Discovery goes through the repository list (`GET _apis/git/repositories` without a project), so the token needs no right to list projects. An owner is a project.
4. A disabled repository is treated as archived.
5. Two detail requests per update pull request: the pull request itself (the list cuts the description at 400 characters) and its policy evaluations. An organisation with a hundred open update pull requests costs about two hundred requests per refresh.
6. CI is read from build validations; optional policies count like required ones; `queued` is pending. In order: any `rejected` or `broken` is failing; else any `queued` or `running` is pending; else any `approved` is passing; else none.
7. Review, in order: the account's id among the reviewers with a vote of 10 or 5 is approved; with -5 or -10, changes requested; a reviewer policy that is queued, running, rejected or broken is review required; else none. A vote cast through a group (`votedFor`) is not looked at. The counter rule of the core is unchanged.
8. Labels for the snapshot come from the detail request; the early filter uses the list's labels when it has them.
9. A 403 on the identity or the repository list, and the sign-in answer, are authentication errors (see the ruling on 403 for single projects below).
10. The link rule compares the organisation as well as the host (see "App").
11. The rate limit headers are reported through `RateLimitReporting`, so the scheduler can stretch its interval as for GitHub. The adapter reports nothing until a header has arrived.
12. The extraction of what the three clients share is put off again, to a change of its own after the GitLab acceptance. Done in [ADR 0025](0025-adapter-support.md): the request slots and the rate limit block moved to `AdapterSupport`; the error mapping and the sending call stay in each client.
13. Fixtures are written from the reference until the owner provides recorded answers.
14. Status comments are matched by the creator's identity id inside the adapter, not by display name, because a display name is not unique and can be changed. Only comments whose author id equals the pull request creator's id reach the core, each carrying the snapshot's `author` string; a pull request without a creator id gets none.
15. An organisation change keeps the token; a platform change does not.
16. The adapter never waits on `Retry-After`. It reports it and lets the scheduler stretch. A `Retry-After` on a successful answer is kept as the reset time of a status with remaining 0; a 429 ends the refresh with `rateLimited`. The wait is plausible only when finite, not in the past and at most one hour; otherwise 60 seconds.
17. An ignore list entry for this platform is `organisation/project/repository`, which is also what "Ignore Repository" writes. The core's `IgnoreList` is not changed.
18. `updatedAt` is the pull request's `creationDate`; Azure DevOps gives no time of the last change in the list.

**Rulings made during the build** (calls of the author; some differ from the design)

- **A repository without `webUrl` gets a built address** (`https://dev.azure.com/<organisation>/<project>/_git/<repository>`, each part percent-encoded) instead of being skipped. A `webUrl` that is present must be `https` on `dev.azure.com` with the organisation as first path segment, no port and no user, or the repository is skipped and counted. A repository without a project is skipped and counted.
- **Status checks do not count for CI yet** (assumption 3). The reviewer policy is "Minimum approval count" plus "Required reviewers", matched by id.
- **The detail wins.** The snapshot takes title, branch, draft, reviewers and merge status from the detail request when it is present, and body and labels too; the list fills in what the detail lacks.
- **A detail failure** of 403 keeps the pull request from the list's data, with a partial error and without comments (whether it comes from a fork is not known). A 404 leaves the pull request out; it is not an error. Any other failure ends the refresh. This replaces the author's earlier call that every failure other than 404 keeps the pull request; the final review of the branch found that a transient 500 then made rows vanish, the counter fall and the change detection forget the pull requests, so their notifications fired again. Changed after the final review.
- **A rejected token ends the refresh.** A 401, a 203 or any 3xx on any request ends it with an authentication error. A 403 or a 404 on one project's list, one detail, one evaluations request or one thread request is a partial error (a 404 on a detail leaves the pull request out). Any other failure of those requests, such as a 500 or an answer that does not decode, ends the refresh with that error, so the app keeps its last list; the same reason as below, applied to one failed project of several. When every project fails, the refresh fails with the first failure. Reason: the app keeps the last list only when the adapter throws, so a refresh that lost every project must not show an empty list as a result. A 404 for the organisation is `unexpected` with a text that names the organisation as not found.
- **Threads** are read only for agent pull requests whose detail was read and shows no fork (`forkSource` absent or the target's own repository), and only for a creator with an id. System comments, deleted comments, comments of other authors and comments without a date are left out.
- **`checkAuth` returns the identity id as login.** The display name is the identity's `providerDisplayName` when there is one. Since 2 December 2026 the app shows that display name for an Azure DevOps account in Test Connection and in the token line of Diagnostics, and the id only when there is no name; the owner asked for it after seeing the id, and confirmed with v0.8.2 that Test Connection shows his name, so his organisation sends `providerDisplayName`.
- **The link rule** (`LinkPolicy.allows(_:host:firstPathSegment:)`): the host must match, the first path segment must equal the organisation without case, and the URL is refused when it has a port, a backslash (also as `%5C`), an empty segment other than one trailing, or a `.` or `..` segment after decoding. Known residual: `/org/..;/x` passes; no browser normalises it that way.
- **An extra repository** whose project or repository part is `.` or `..` is left out. An extra repository that is not in the repository list is named in Diagnostics as not readable; the refresh goes on.
- **Diagnostics** shows the budget line as "remaining of limit" with the whole minutes until the reset appended ("150 of 200 left, resets in 5 min"). The owner asked for the reset time after the build; the lines of GitHub and GitLab are unchanged. *On 2 December 2026 the owner asked for the same line for GitHub, so every account whose adapter reports a budget shows the reset time; GitLab reports no budget and keeps its sentence.* The security and permission lines mirror the GitLab sentences.
- **The organisation is the account's login.** Changing it drops the list (the cache is keyed by the account's identity) and keeps the token. Changing the platform makes the token unreachable and drops the list.

**The client**

- One entry point, `RESTClient.get`, takes an `Endpoint` (path parts and query items, no method, no body) and builds the URL itself. Path parts are percent-encoded one by one, so a name with a space, a slash or a `%` cannot change the path. The client has no way to send anything but a GET.
- The token goes as `Authorization: Basic` with the base64 of `:<token>`, to `dev.azure.com` only. The client follows no redirect at all. Requests handle no cookies, because several accounts share one session and one host.
- At most six requests are in flight at once. Pull requests are read in pages of 100 by `$top` and `$skip` until a page is not full or adds nothing new, at most 50 pages for a project; a project that never stops is named in Diagnostics. A page counts as full by the number of entries the service sent, before malformed ones are dropped, and a project is named only when the last page read was full.
- Errors: 401, 203 and every 3xx are `auth`; 403 is `auth` except on the four request kinds named above, where it is tolerated; 429 is `rateLimited`; 502, 503 and 504, no connection, a timeout and a TLS failure are `network`; anything else is `unexpected`, with no token and no response body.

**What a refresh reads**

1. The identity. 2. The repository list of the organisation. 3. For each project that is switched on, and the project of each extra repository, the active pull requests, in pages. 4. The early filter: disabled repositories and forks are dropped unless the scope includes them, then `OriginClassifier` drops what is no dependency update before any detail is read. 5. For each remaining pull request, the pull request itself and its policy evaluations. 6. For agent pull requests, the threads.

The number of requests is 2 plus the projects (more with paging), plus 2 for each update pull request, plus 1 for each agent pull request. Diagnostics shows the counts and the request count, and `repositoriesRead` is set as the GitLab adapter does.

**Mapping to the snapshot**

| Snapshot | Azure DevOps |
| --- | --- |
| `platform` | `.azureDevOps` |
| `repository.host`, `owner`, `name` | `dev.azure.com`, `<organisation>/<project>`, the repository's name |
| `repository.webURL` | the repository's `webUrl`, or the built address |
| `number` | `pullRequestId` |
| `title`, `body` | `title`, and `description` from the detail request |
| `webURL` | built: `https://dev.azure.com/<organisation>/<project>/_git/<repository>/pullrequest/<id>`, each part percent-encoded |
| `author` | `createdBy.displayName`; empty when missing |
| `headBranch` | `sourceRefName` without `refs/heads/` |
| `labels` | the label names (detail first, then the list) |
| `isDraft` | `isDraft` |
| `mergeable` | `mergeStatus` `conflicts`: conflicting; `succeeded`: clean; anything else: unknown |
| `commitMessages` | empty (only the Dependabot parser reads them) |
| `hasLinkedSecurityAlert` | always false; the security flag comes from the core's rules (label `security`, `[security]` in a Renovate title) |

Renovate is recognised by the core as before: the branch prefix `renovate/`, a bot author named `renovate`, or a name in the settings' Renovate accounts. On Azure DevOps the author is a display name, not a login; the branch prefix is what the owner's setup relies on. Nothing in the core changes.

**App**

- "Add account" offers GitHub, GitLab and Azure DevOps. For Azure DevOps the form asks for the organisation and shows no host field, no credential source and no `gh` path. An address pasted into the field (`https://dev.azure.com/contoso` or `contoso.visualstudio.com`) is refused with a text that says to enter the organisation's name only. The help text under the token field asks for a personal access token for this organisation with the scope "Code (Read)" and nothing else.
- The token is read from the keychain only; `gh` is never started. The keychain entry is `<id>|azuredevops|dev.azure.com`.
- The owner switches are labelled as projects for this platform; extra repositories are entered as `project/repository`, split at the first slash, and every part is percent-encoded where it is used. Where the app or the core splits a full name it splits at the last slash (ADR 0022); tests use names with spaces.
- Diagnostics for an Azure DevOps account shows no GitHub CLI row, and explains a rejected token, the budget when the adapter has one, and the permission and security lines with wording that fits.
- Every new text has a key in `L10n` in English and German. The previews of the new states compile; no person looked at them during the build. On 2 December 2026 the owner looked at the five that show states hard to reach in the running app (the refused organisation in the account and in the add sheet, the token of another organisation, the unknown platform, Diagnostics with three platforms) and found them right.

**Rules that change**

- `AGENTS.md`: POST is set in exactly one place per GraphQL adapter target, its GraphQL client. The Azure DevOps client sets no HTTP method and sends no body; it can only send a GET. Requests leave the app through the one client of each adapter target, and Sparkle.
- `scripts/check-read-only.sh`: the Azure DevOps REST client is a third place that may send a request. Inside the whole `AzureDevOpsAdapter` target the strings `httpMethod`, `httpBody`, `"POST"`, `"PUT"`, `"PATCH"`, `"DELETE"` and upload calls must not occur at all. The checks for the two GraphQL clients stay as they were. `scripts/test-read-only.sh` proves that a method, a body or a second place that sends requests added to the target fails the check. The adapter's `ReadOnlyTests` prove that every request of a full refresh against the fake server is a GET without a body.
- `docs/SPEC.md`: the non-goal line, the architecture table, M7 delivery 3 and a section "Azure DevOps adapter".

## Consequences

- **Two requests per update pull request, one more for an agent pull request.** An organisation with a hundred open update pull requests costs about two hundred requests per refresh, against a limit of 200 TSTUs in five minutes that Azure DevOps counts by cost, not by number. The adapter reports the budget once the service sends it and the scheduler stretches the interval; nothing limits the count.
- **The policy evaluations endpoint is a preview** (`7.1-preview.1`). Microsoft may change or retire it. When the request fails for one pull request, CI is none and the review state comes from the votes alone, with a partial error.
- **If the list carries no labels, a pull request that is an update by its label alone is not found.** One that has the branch prefix, the bot author or the title is found, and its labels come from the detail request.
- **Status checks do not turn CI red or green** until their policy type id is known. A pull request whose only gate is a status check shows CI none.
- **A vote through a group is not seen.** If the account approved only as a member of a group, its own entry has no vote, and the pull request counts until someone casts a vote as the account itself.
- **A comment by another account than the creator is not read**, even when it is the agent's, because the adapter compares identity ids. An agent that writes its status comment under another identity than the pull request's creator shows no status on this platform.
- A pull request from a fork never has its threads read (ADR 0020), and a pull request whose detail could not be read has none either.
- The residual `/org/..;/x` in the link rule passes. No browser normalises it, so it stays inside the organisation's path.
- No Dependabot service on Azure DevOps. A pull request of a pipeline that runs Dependabot shows when a rule of the core matches: its branch starts with `dependabot/` (then it is a Dependabot update, with package and versions from the title), or it has the label `dependencies`. This sentence first named the label only; a test added on 2 December 2026 (`DependabotTests`) showed that the branch rule already applied. Dependabot's commit messages are not read, and a branch with another separator (`dependabot-…`) matches no rule. No Advanced Security alerts, no build results from the Build API, no TFVC, no Microsoft Entra sign-in. `tokenCanWrite` and `securityAlertsReadable` stay `nil`.
- Microsoft retires personal access tokens that are valid for all organisations ("global" tokens). A token for one organisation is not affected. The documents say to create the token for the single organisation.
- The client logic (request slots, error mapping, rate limit handling) exists a third time. The extraction of what the three clients share is put off again, to a change of its own after the GitLab acceptance. Done in [ADR 0025](0025-adapter-support.md): the request slots and the rate limit block moved to `AdapterSupport`; the error mapping and the sending call stay in each client.
- A file that imports all adapters sees three public `TokenProvider` aliases, as in ADR 0022; the app never names one.
- **Nothing was run against a real Azure DevOps organisation during the build.** The owner accepted the adapter on 2 December 2026 with his checklist run on v0.8.0. The adapter was built from the REST reference, and the first release that contains it is made before the owner's checks, because he can test only a released app; what the checks change comes in a later release. The section "Azure DevOps (live mode)" of the manual checklist, which starts with `scripts/azure-devops-owner-checks.sh`, is the acceptance.
