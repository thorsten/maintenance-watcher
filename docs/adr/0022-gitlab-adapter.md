# 0022: GitLab adapter (M7, delivery 2)

- Status: accepted (owner decisions of 1 December 2026 marked as such; the calls the author made are named as calls)
- Changes the rules "the app never writes" and "requests leave the app" in `AGENTS.md`, and the specification's M7 and "Credentials".
- Design: [docs/superpowers/specs/2026-12-01-gitlab-adapter-design.md](../superpowers/specs/2026-12-01-gitlab-adapter-design.md). Where the two differ, this record is the truth.
- Builds on ADR 0021 (several accounts). Delivery 3 is the Azure DevOps adapter.

## Context

The owner maintains at least fifteen projects on self-hosted GitLab, version 18, Community Edition and Enterprise Edition. He reaches some projects through a group and some as a direct member. A self-hosted Renovate opens the update merge requests under its own bot user. He wants them in the same list and the same counter as his GitHub pull requests. Delivery 1 stored an account of the platform `gitlab` but did not use it.

## Decision

**Owner decisions**

- **Approach A: GraphQL with an own client in an own target.** `GitLabAdapter` is a sibling of `GitHubAdapter` in `Packages/MaintenanceCore`. It depends on `MaintenanceCore` only, and the GitHub adapter is not touched.
  - Not B, one client for both adapters: it rebuilds the tested GitHub path, and it draws an abstraction from two examples. Azure DevOps has no GraphQL and may not fit it.
  - Not C, REST with GET only: pipeline state and approvals take one request per merge request, and the rule "requests leave through the GraphQL client" would fall now instead of in delivery 3.
- **Membership-based discovery.** The adapter reads the projects the account is a member of (`projects(membership: true)`). That covers a group, a subgroup, a single project and the account's personal projects. An owner is the first part of a project's full path, so an owner switch in Settings still works. Projects the account can only see are not read.
- **Mapping to the snapshot** (same things as a GitHub pull request):
  - CI from the head pipeline: `SUCCESS` is passing, `FAILED` failing, the waiting and running states are pending (`MANUAL` and `SCHEDULED` too, call 3), `CANCELED`, `SKIPPED`, no pipeline and unknown values are none.
  - Review, in this order: the account's user is among the approvers: approved. The account's user is a reviewer in the state `REQUESTED_CHANGES`: changes requested. `approved` is false: review required. Otherwise none. What `approved` means depends on the edition, see "What `approved` means" below.
  - Conflicts: `conflicts` true is conflicting, false is clean, and unknown while GitLab has not checked yet (detailed status `CHECKING`, `UNCHECKED` or `PREPARING`).
  - Security: the core's rules only (label `security`, `[security]` in a Renovate title). There are no linked alerts.
  - The counter rule is unchanged: a merge request counts while it is not a draft and not approved by the account's user.
- **Token from the keychain, scope `read_api`.** A GitLab account never starts `gh`, whatever its credential source says. The keychain entry is `<id>|gitlab|<host>`; the legacy entry is not read. The token goes to the configured host only.
- **HTTPS on port 443, no path prefix** (call 1). The form refuses a host with a port or a path and says so.
- **GitLab 18.0 Community Edition is the floor** (call 2). The reference documentation does not tell the editions apart, so every field was looked up in GitLab's source at tag `v18.0.0-ee`, outside the `ee/` directory. The result is in [docs/GITLAB-QUERIES.md](../GITLAB-QUERIES.md).
  - `approvalsLeft` is defined under `ee/` only. It is not used; "review required" comes from `approved`.
  - `Project.isForked` exists in 18.0 and is used instead of `forkedFrom`.
  - The reviewer state `REQUESTED_CHANGES` exists, so "changes requested" stays.
- **What `approved` means** (found in the final review; differs from the design). The design assumed that `approved` is true without approval rules, so that "review required" would never show there. GitLab's source at `v18.0.0-ee` says otherwise:
  - The GraphQL field `approved` calls `approved?` (`app/graphql/types/merge_request_type.rb`).
  - `app/models/concerns/approvable.rb` defines `approved?` as `approvals.present?`: true as soon as anyone has approved.
  - `ee/app/models/concerns/ee/approvable.rb` overrides it with the approval state only when `approval_feature_available?`, that is when the project has the licensed feature `merge_request_approvers`.
  - So on Community Edition, and on Enterprise Edition without that feature, every merge request that nobody has approved yet shows "review required", and one approval by anyone turns it to none. With approval rules on Enterprise Edition it means "required approvals are missing".
  - **Decision: the mapping stays.** No Community Edition field says "required approvals are missing", and the counter does not depend on the review state (it counts until the account's user approves). Removing "review required" for GitLab would be a one-line change in `Mapping.reviewState`. The owner's check on both editions is in the manual checklist.
- **No rate limit report** (call 7). GitLab reports no budget in GraphQL, so the adapter is no `RateLimitReporting`. The scheduler stretches the interval only after a 429.
- **No token rights report** (call 5 for 403). GitLab does not say what a token may do. `tokenCanWrite` stays `nil`. A 403 is an authentication error, as a 401 is.

**The client**

- One POST site, `GraphQLClient.swift`, sends only the documents in `Queries.swift`: `CurrentUser`, `Projects`, `MergeRequests` and `Notes`. All are queries; a test proves it.
- Requests handle no cookies (`httpShouldHandleCookies` is off). All accounts share one session, so a cookie that one instance sets must not reach another account's request on the same host.
- The client follows no redirect at all. A 3xx answer is an unexpected status. This keeps the token on the configured host.
- A wait from `Retry-After` or `RateLimit-Reset` counts only when it is plausible (finite, not in the past), and never exceeds one hour. Otherwise the wait is 60 seconds.
- No error text contains a token or a response body.

**Query cost**

- GitLab refuses a query above a complexity limit: 200 without a token, 250 with one (18.0 source). Measured on gitlab.com without a token on 1 December 2026: two projects with 50 merge requests each score 145, three score 216 and are refused. Notes for up to 50 merge requests per request score 67. Pages of 100 projects score 21.
- The limits of the owner's instances could not be measured. When GitLab refuses a query as too complex, the adapter reads once more, one project per request with half the page size, and Diagnostics says so. A second refusal fails the refresh with that message.

**Scope and filtering**

- An extra repository is read even when its top-level group is switched off. It is a deliberate entry.
- Archived projects and forks are dropped unless the scope includes them.
- `OriginClassifier` drops merge requests that are no dependency update before notes are read. Notes are read only for agent merge requests whose source and target project are the same.

**Nested groups**

- `RepositoryRef.owner` holds the full namespace path (`group/subgroup`), so `fullName` is the project's full path. Extra repositories of a GitLab account have two or more parts; a GitHub account keeps exactly two.
- Paths go into queries as variables, after a check against GitLab's path alphabet. Where the app or the core splits a full name, it splits at the last slash.

**Rules that change**

- `AGENTS.md`: POST is set in exactly one place per adapter target, its GraphQL client. Requests leave the app through the adapters' GraphQL clients and Sparkle.
- `scripts/check-read-only.sh` checks both clients the same way: no `httpMethod` or `"POST"` outside them, exactly one `httpMethod` in each, no mutation in either `Queries.swift`.

**App**

- "Add account" asks for the platform. The platform of an existing account can be changed (call 6); that drops its list and token.
- Diagnostics for a GitLab account shows no GitHub CLI row. It has a security line, a budget line and a permission line with GitLab wording, and a neutral text for partial errors.
- Diagnostics shows "Requests: N for M projects" when the adapter counts the projects it read (`RefreshDiagnostics.repositoriesRead`, nil by default; only the GitLab adapter sets it). The line carries no name. "Owners: 0 searched" is info, not a failure, for an account whose platform does not report alerts and rights: a GitLab account that is a member of no project gets an empty list and no error.
- An account that cannot use `gh` is told to save a token in Settings when its token is refused, not to run `gh auth login`: in the popover, in Test Connection and in the last error of Diagnostics.
- A platform this version knows is kept in lower case (`github`, `gitlab`) in the settings, on decode and when an edit is applied; an unknown platform keeps its spelling. A token saved under another spelling of the platform (an account written by hand as `GitLab`) is still found and taken over under the lower-case name.

## Consequences

- **Cost grows with member projects and their open merge requests**, not with the size of the instance. There is no server-side filter by author or label (call 11). Diagnostics shows the counts and the request count; nothing limits them.
- A member project that answers nothing on a page is skipped without a Diagnostics line. Only an extra repository that answers `null` is named.
- "Review required" has two meanings. With approval rules on Enterprise Edition it means required approvals are missing. On Community Edition, and on Enterprise Edition without the approval feature, it means nobody has approved yet; one approval by anyone turns it to none. The counter is not affected.
- No Dependabot on GitLab. A Dependabot merge request shows only when a generic rule matches (label `dependencies`).
- No vulnerability reports; they need the Ultimate tier.
- The 18.0 scores can differ a little from the gitlab.com measurement; 145 leaves 55 points under 200.
- On Linux the redirect refusal is tested at the delegate only; the full path through `URLSession` runs on macOS. swift-corelibs-foundation stops when a protocol reports a redirect.
- The client logic and the `concurrently` helper exist once per adapter target. Delivery 3 should extract what the two clients share, when Azure DevOps shows the third shape. Put off again: ADR 0024 builds a third client and leaves the extraction to a change of its own after the GitLab acceptance. Done in [ADR 0025](0025-adapter-support.md).
- A file that imports both adapters sees two public `TokenProvider` aliases. The app imports both in `App/Sources/AdapterFactory.swift`, but never names `TokenProvider`; it passes closures to the adapters' initialisers.
- Fixtures were recorded on gitlab.com without a token, trimmed, with personal names replaced; some entries are hand-written and marked so. They are to be replaced by answers from the owner's instances if he provides them.
- The previews of the GitLab states compile but no person looked at them during the build. On 2 December 2026 the owner looked at "Diagnostics, three platforms", which shows the GitLab lines; the other GitLab previews show states he saw in the running app during the acceptance.
- **Nothing was run against a real GitLab instance during the build.** The section "GitLab" of the manual checklist is the acceptance by the owner. He ran it on 2 December 2026 on an Enterprise Edition instance and reported that it passed; the item for Community Edition was not run.
