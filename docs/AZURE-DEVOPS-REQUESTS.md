# Azure DevOps requests

Every request the Azure DevOps adapter sends, recorded as the specification asks. Every request is an HTTP
GET against `https://dev.azure.com/<organisation>/`; the adapter has no other kind of request.

Everything below was read on 2 December 2026 on the pages named in each section (Microsoft Learn, REST
reference version 7.1 unless stated otherwise). Where Microsoft's reference says nothing, the section says
"not documented in the REST reference" and names the source, if any, or says that the value is unverified.
An unverified value is not a fact: it is established by the owner's check ("Checked on the owner's
organisation", at the end) or the adapter must not rely on it.

Scope. Every endpoint below lists the OAuth scope `vso.code` as its security scope in the reference (the
thread list also lists `vso.threads_full`, which also allows writing; it is not needed). That the token form
labels this scope "Code (Read)" is the owner's wording from the specification; no page read for this
document maps the form's label to `vso.code`. Treat the label as unverified until the owner's token works
in the checks below.

## Authentication

Source: <https://learn.microsoft.com/en-us/azure/devops/organizations/accounts/use-personal-access-tokens-to-authenticate?view=azure-devops>,
checked 2 December 2026.

- A personal access token is sent as HTTP Basic. The page says: "The username can be empty. Base64-encode the
  string `:{PAT}`, and use the resulting value in this header: `Authorization: Basic BASE64_ENCODED_PAT`".
  Its curl example is `curl --user ":${AZURE_DEVOPS_PAT}" ...`.
- A token can be restricted to one organisation (the form of the token the adapter asks for). The page says
  that global PATs are being retired: one passage says "All existing global PATs stop working on January 27,
  2027", another, in the best-practice list, says "Global PATs stop working on December 1, 2026". The two
  dates in the same page differ; the safe reading is that a token must be created for the single
  organisation.
- Some APIs (Organizations, Profiles, PAT lifecycle) need Microsoft Entra tokens; the page does not say that
  any API used here is among them.
- Status for a missing or wrong token: the page does not say. The page
  <https://learn.microsoft.com/en-us/azure/devops/integrate/how-to/call-rest-api?view=azure-devops> lists
  "401 Unauthorized: Authentication failed or missing" and "403 Forbidden: User lacks permission for
  operation" and "404 Not Found: Resource doesn't exist or no permission to view".
- A 203 with an HTML sign-in page, or a redirect to a sign-in address, for a missing or wrong token: not
  documented in the REST reference, and not on either page above. A redirect was observed once, on
  2 December 2026: `302` with `text/html` for an invalid token and a placeholder organisation (see "Checked on
  the owner's organisation"); which of the two caused it is not known. A 203 has not been observed. The client
  treats 203, every 3xx and 401 as `.auth` and follows no redirect. A run with a wrong token against a real
  organisation is an item of the manual checklist.

## Failures of a request

Which failure ends a refresh and which costs only the data of one request (a rule of the code, not a statement of
the reference):

- A 401, a 203 and every 3xx end the refresh with an authentication error, on every request. A 429 and a lost
  connection end it too, as do 502, 503 and 504.
- A 403 is an authentication error on the identity and the repository list; the refresh also fails when every
  project's list answers 403. On a project's list, a pull request's detail, its policy evaluations and its threads
  a 403 costs only that request's data (a partial error); the pull request stays listed from what was read.
- A 404 is tolerated on the same four kinds of request: on a project list it is a partial error, on a detail the
  pull request is left out without an error, on evaluations CI is none with a partial error, on threads the
  pull request has no comments with a partial error.
- Any other failure of a project list, a detail, an evaluations or a threads request (another status such as 500,
  or an answer that does not decode) ends the refresh with an error. The app keeps its last list, so a transient
  failure does not make rows disappear and notify again. Single malformed entries inside a list are skipped and
  counted; that is not a failed request.

## Rate limits

Source: <https://learn.microsoft.com/en-us/azure/devops/integrate/concepts/rate-limits>, checked 2 December
2026.

| Header | What the page says |
| --- | --- |
| `Retry-After` | "how long to wait before you send your next request ... Units: seconds." The best-practice text says: "If you receive it in a response, wait the specified time before sending another request. The response still returns HTTP 200, so retry logic isn't required." |
| `X-RateLimit-Limit` | "Total number of TSTUs allowed before delays are imposed." |
| `X-RateLimit-Remaining` | "Number of TSTUs remaining before delays start. If requests are already delayed or blocked, it's 0." |
| `X-RateLimit-Reset` | "Time when, if all resource consumption stops immediately, tracked usage returns to 0 TSTUs. Expressed in Unix epoch time." |
| `X-RateLimit-Delay` | "How long the request is delayed. Units: seconds with up to three decimal places." |
| `X-RateLimit-Resource` | A custom string for humans; "not relying on it for computation". |
| `X-RateLimit-Cost` | "If present, indicates TSTUs consumed by this request". |

- "Except for `X-RateLimit-Delay`, all these headers are sent before requests start getting delayed."
- Blocked requests get HTTP 429 and a message starting `TF400733`. The global limit is 200 TSTUs in any
  sliding five-minute window; delays range up to 30 seconds per request.
- The page does not say how a 429 carries its reset time beyond the headers above. The adapter's rule (finite,
  not in the past, at most an hour, otherwise 60 seconds) is the specification's, not Microsoft's.

## Identity

- URL template: `GET https://dev.azure.com/{organization}/_apis/connectionData?api-version=7.1-preview.1`
- Parameters used: `api-version` only.
- Fields read: the user's id and display name, from the object `authenticatedUser`. The names of the fields
  are unverified (see below).
- Scope: unverified. The call must work with a token whose only scope is `vso.code`; this is the owner's
  check (a).
- Reference page: **not documented in the REST reference.** Neither the REST reference index pages searched
  nor the pages read for this document have a page for `connectionData`.
- What was found, outside the reference, and what is only a report from a third party:
  - A third-party project (read 2 December 2026) reports that
    `connectionData` rejects `api-version=7.1` with HTTP 400 and that `7.1-preview.1` works. The page does not
    name the field with the user's id.
  - A web search result summary (not a page read in full) says that on Azure DevOps Server a request with
    `7.1-preview` returned 200 and `7.1` returned 400, and that a tutorial reads
    `authenticatedUser.providerDisplayName`. The summary itself is unverified. The field is confirmed: on
    2 December 2026 the owner saw his name in Test Connection with v0.8.2, so his organisation sends it.
  - The call-rest-api page above says: "Always specify the API version with every request" and that preview
    versions have the form `7.2-preview.1`. It does not mention `connectionData`.
- Conclusion: the version `7.1-preview.1` is a third-party report, not a fact. Whether the call answers with
  a `vso.code` token, and which field of `authenticatedUser` holds the id, is unverified and decided by the
  owner's check (a).

## Repositories

- URL template: `GET https://dev.azure.com/{organization}/_apis/git/repositories?api-version=7.1`
  (the reference shows the form with `{project}` and a sample request without it; `project` is not required).
- Parameters used: `api-version`. Parameters that exist and are not used: `includeLinks`, `includeAllUrls`,
  `includeHidden` (default false, so hidden repositories are not returned).
- Fields read, from `GitRepository`: `id`, `name`, `isFork`, `isDisabled`, `webUrl`, and from its `project`
  (`TeamProjectReference`): `id`, `name`.
- Scope: `vso.code`.
- Reference: <https://learn.microsoft.com/en-us/rest/api/azure/devops/git/repositories/list?view=azure-devops-rest-7.1>
- Checked: 2 December 2026.
- Notes: the page's sample response for the call without a project shows `id`, `name`, `url`, `project`,
  `defaultBranch` and `remoteUrl` but not `isFork`, `isDisabled` or `webUrl`; those are in the page's field
  table for `GitRepository` ("True if the repository is disabled", "True if the repository was created as a
  fork"). Whether the real answer carries them is not shown by the sample. The page does not describe paging
  for this call; it returns an array under `value`.

## Pull requests of a project

- URL template: `GET https://dev.azure.com/{organization}/{project}/_apis/git/pullrequests?searchCriteria.status=active&$top={n}&$skip={n}&api-version=7.1`
- Parameters used: `searchCriteria.status` (enumeration `PullRequestStatus`: `notSet`, `active`, `abandoned`,
  `completed`, `all`; "Defaults to Active if unset"), `$top` ("The number of pull requests to retrieve"),
  `$skip` ("The number of pull requests to ignore. For example, to retrieve results 101-150, set top to 50 and
  skip to 100"), `api-version`. `project` is required here ("Project ID or project name").
- Fields read, from `GitPullRequest`: `pullRequestId`, `title`, `description`, `createdBy` (`id`,
  `displayName`), `creationDate`, `sourceRefName`, `isDraft`, `mergeStatus`,
  `forkSource`, `labels`, `reviewers`, `repository` (`id`, `name`, `isFork`, `isDisabled`, `webUrl`,
  `project`).
- Paging end (the adapter's rule, not the reference's): a page is full when the service sent `$top` entries,
  counted before malformed entries are dropped. Paging stops at a page that is not full, or at a page that decoded
  entries and added none that was new; it also stops after the bound of pages, and names the project in the
  partial errors only when the last page read was full, that is when more may exist.
- Scope: `vso.code`.
- Reference: <https://learn.microsoft.com/en-us/rest/api/azure/devops/git/pull-requests/get-pull-requests-by-project?view=azure-devops-rest-7.1>
- Checked: 2 December 2026.
- Notes:
  - The page says: "description field will be truncated up to 400 symbols in the result". The adapter reads
    the single pull request for the full text.
  - `labels` is a field of `GitPullRequest` (`WebApiTagDefinition[]`: `id`, `name`, `active`, `url`), but the
    page's sample response for this call contains no `labels`, and the page does not say whether the list
    fills it. Unverified; the owner's check (b).
  - `mergeStatus` values (`PullRequestAsyncStatus`): `notSet`, `queued`, `conflicts`, `succeeded`,
    `rejectedByPolicy`, `failure`.
  - Reviewer votes (`IdentityRefWithVote.vote`): 10 approved, 5 approved with suggestions, 0 no vote, -5
    waiting for author, -10 rejected. `votedFor` holds the groups or teams a vote counted for. `isRequired`
    marks a required reviewer.
  - The page gives no default or maximum for `$top`, and no statement about the order of the results.
  - `searchCriteria.includeLinks`, `maxCommentLength` ("Not used") and the other search criteria are not
    used.
  - `GitPullRequest.forkSource` is "If this is a PR from a fork this will contain information about its
    source" (`GitForkRef`, with `repository`).

## A single pull request

- URL template: `GET https://dev.azure.com/{organization}/{project}/_apis/git/repositories/{repositoryId}/pullrequests/{pullRequestId}?api-version=7.1`
- Parameters used: `api-version`. `repositoryId` is required ("The repository ID of the pull request's
  target branch"); `project` is optional. There is no variant without a repository on this page. Parameters
  that exist and are not used: `includeCommits`, `includeWorkItemRefs`; `$skip`, `$top` and
  `maxCommentLength` are "Not used".
- Fields read, from `GitPullRequest`: `description` (full), `labels`, `reviewers` (`id`, `vote`), `createdBy`, `mergeStatus`, `forkSource`, `isDraft`, `title`, `sourceRefName`.
- Scope: `vso.code`.
- Reference: <https://learn.microsoft.com/en-us/rest/api/azure/devops/git/pull-requests/get-pull-request?view=azure-devops-rest-7.1>
- Checked: 2 December 2026.
- Notes: the page has no sample response. That the single pull request carries the full description and the
  labels is not stated either; `labels` and `description` are in the field table, and nothing says they are
  left out. Unverified until a recorded answer exists. The pull request's `artifactId` field is documented
  as `vstfs:///Git/PullRequestId/{projectId}/{repositoryId}/{pullRequestId}`; this is not the form the policy
  evaluations use (next section).
- The pull request labels page (<https://learn.microsoft.com/en-us/rest/api/azure/devops/git/pull-request-labels/list?view=azure-devops-rest-7.1>,
  `GET .../repositories/{repositoryId}/pullRequests/{pullRequestId}/labels?api-version=7.1`, scope `vso.code`)
  is a separate way to read labels; it is not used unless the owner's check (b) and a recorded single pull
  request show that `labels` is missing there too.

## Policy evaluations

- URL template: `GET https://dev.azure.com/{organization}/{project}/_apis/policy/evaluations?artifactId=vstfs:///CodeReview/CodeReviewId/{projectId}/{pullRequestId}&api-version=7.1-preview.1`
- Parameters used: `artifactId` (required; "A string which uniquely identifies the target of a policy
  evaluation"), `api-version` (the page says: "This should be set to '7.1-preview.1'"). The page names the
  artifact id template for a pull request: `vstfs:///CodeReview/CodeReviewId/{projectId}/{pullRequestId}`;
  `projectId` is the project's id (a UUID), `pullRequestId` is the number. Not used: `includeNotApplicable`
  (default: not applicable records are left out), `$top`, `$skip`.
- Fields read, from `PolicyEvaluationRecord`: `status`, `configuration` (`PolicyConfiguration`:
  `type`), with `type` a `PolicyTypeRef` (only `id` is read). Not read: `isBlocking`, `isEnabled`,
  `displayName`, `context` ("Internal context data"), `settings`.
- `status` values (`PolicyEvaluationStatus`): `queued` ("either queued to run, or is waiting for some event
  before progressing"), `running`, `approved`, `rejected`, `notApplicable`, `broken`.
- Scope: `vso.code`.
- Reference: <https://learn.microsoft.com/en-us/rest/api/azure/devops/policy/evaluations/list?view=azure-devops-rest-7.1>
- Checked: 2 December 2026.
- Notes: the version on this page is the preview `7.1-preview.1` (page header "API Version: 7.1-preview.1").
  The page has no sample response, so the shape of a build validation's record is unverified until the
  owner's check (c).

## Pull request threads

- URL template: `GET https://dev.azure.com/{organization}/{project}/_apis/git/repositories/{repositoryId}/pullRequests/{pullRequestId}/threads?api-version=7.1`
- Parameters used: `api-version`. Not used: `$iteration`, `$baseIteration`. The page documents no paging.
- Fields read, from `GitPullRequestCommentThread`: `isDeleted` (thread), `comments`, and from each
  `Comment`: `author.id`, `content`, `isDeleted`, `commentType`, `lastUpdatedDate`.
- `commentType` values: `unknown`, `text` ("a regular user comment"), `codeChange`, `system` ("a system
  message"). In the sample the status-update comments of the service are `system`, a user's remark is `text`.
  A deleted comment in the sample has `isDeleted: true` and no `content`.
- Scope: `vso.code` (the page also lists `vso.threads_full`, "read and write").
- Reference: <https://learn.microsoft.com/en-us/rest/api/azure/devops/git/pull-request-threads/list?view=azure-devops-rest-7.1>
- Checked: 2 December 2026.
- Notes: `Comment.id` is an `int16`, "unique to a pull request"; replies carry `parentCommentId`.

## Policy types

Source for the type ids: the sample response of
<https://learn.microsoft.com/en-us/rest/api/azure/devops/policy/configurations/list?view=azure-devops-rest-7.1>
(`GET .../{project}/_apis/policy/configurations?api-version=7.1`, scope `vso.code`), checked 2 December 2026.
The sample is an example from Microsoft's fictional organisation, not a statement of the ids in prose; the
ids are those of the policy types, which the same page describes as `PolicyTypeRef.id`, "The policy type ID".
Each id was seen together with its display name in the sample, and with the settings that fit the name
(for example `buildDefinitionId` for the build policy, `minimumApproverCount` for the approval count).

| Policy | Display name in the sample | Type id | Status |
| --- | --- | --- | --- |
| Build validation | `Build` | `0609b952-1397-4640-95ec-e00a01b2c241` | from the sample only; to be confirmed by the owner's check (c) |
| Status check | not on any page read | unknown | not documented in the REST reference; see below |
| Minimum number of reviewers | `Minimum approval count` | `fa4e907d-c16b-4a4c-9dfa-4906e5d171dd` | from the sample only |
| Required reviewers | `Required reviewers` | `fd2167ab-b0be-447a-8ec8-39368250530e` | from the sample only |

- The pages <https://learn.microsoft.com/en-us/rest/api/azure/devops/policy/types/list?view=azure-devops-rest-7.1>
  and `.../policy/types/get?view=azure-devops-rest-7.1` (`GET .../{project}/_apis/policy/types?api-version=7.1`,
  scope `vso.code`) define the call that lists all types of a project with `id`, `displayName` and
  `description`, but have no sample response and list no ids.
- The branch policy pages read (<https://learn.microsoft.com/en-us/azure/devops/repos/git/branch-policies-overview?view=azure-devops>
  and <https://learn.microsoft.com/en-us/azure/devops/repos/git/pr-status-policy?view=azure-devops>) name the
  policies ("Require a minimum number of reviewers", "Add Build Validation policies", "Add Status Check
  policies", "Automatically included reviewers") but give no type ids.
- The specification calls the policy "minimum number of reviewers"; the sample's display name for the same
  type is "Minimum approval count". The adapter recognises types by id, not by name.
- The id of the status policy is not on any page read. Until it is known, the adapter cannot recognise a
  status check by id. The owner's check (c) prints the type ids and display names of one pull request's
  records; if that pull request has no status policy, the id stays unknown. The adapter decision
  (recognise a status check by id, or treat any record that is not one of the reviewer types as a check) is
  made for now: a status check is not recognised until its id is known.
- A policy type that none of these ids matches is ignored by the CI rule.

## Unconfirmed assumptions

The adapter was built from the reference above and not run against a real organisation (the owner could not run the
checks and decided on 2 December 2026 to build against the documentation). These points are unconfirmed. Each is
marked so in the code where it is used, is recorded in ADR 0024 and is an item of the section "Azure DevOps (live
mode)" of the manual checklist, which starts with `scripts/azure-devops-owner-checks.sh`.

1. Identity: `connectionData` with `api-version=7.1-preview.1` answers for a token with "Code (Read)" only; the
   user's id is `authenticatedUser.id` and the display name `authenticatedUser.providerDisplayName`. Check (a).
2. The pull request list may or may not carry `labels`; they are decoded as optional. Check (b).
3. The id of the status check policy is unknown; the adapter's set for it is empty, so a status check does not
   count for CI. The ids of build validation and of the two reviewer policies are from a sample response. Check (c).
4. In the repository list `isFork`, `isDisabled` and `webUrl` are optional; a missing `isFork` or `isDisabled`
   means false. When `webUrl` is missing, the adapter builds
   `https://dev.azure.com/<organisation>/<project>/_git/<repository>` (each part percent-encoded); when it is
   present it must be `https` on `dev.azure.com` under the organisation, or the repository is skipped and counted.
   Check (d).
5. The single pull request carries the full description and the labels. Check (e).
6. A request that is not accepted may answer 302 with HTML (seen once with placeholders) or 203; the client maps
   every 3xx, 203 and 401 to an authentication error and follows no redirect. A wrong token against a real
   organisation is an item of the manual checklist.

The decision named as open in "Policy types" (recognise a status check by id, or treat any record that is not a
reviewer type as a check) is made for now: status checks are not recognised until their id is known.

## Checked on the owner's organisation

The script's five answers are pending. The owner runs the checks in his own terminal and reports the answers;
they are recorded here without organisation, project, user names or ids (Microsoft's policy type ids may be
recorded).

First use of the released app (v0.8.0) by the owner on one of his organisations, on 2 December 2026, with a
token that has the scope "Code (Read)" and nothing else: Test Connection succeeds, and after a refresh the
list matches what Azure DevOps shows. That is the owner's report of what the app shows, not the script's
output; it does not say which fields each answer carries.

One run with placeholder entries, on 2 December 2026: an invalid token, and a placeholder as organisation,
project and pull request. Each of the four requests sent (identity, pull request list, policy evaluations,
repository list) answered `302` with `text/html; charset=utf-8`, not JSON. The run does not tell whether the
invalid token or the placeholder organisation caused the redirect. It confirms that a request that is not
accepted can be answered with a redirect to an HTML page instead of a 401; the client reports every 3xx as an
authentication error and follows no redirect.

- (a) The identity: does `_apis/connectionData` answer for a token with "Code (Read)" only, with which
  `api-version`, and which field of `authenticatedUser` holds the user's id? Confirmed through the app on
  2 December 2026: with `api-version=7.1-preview.1` and a token with "Code (Read)" only, the request answers
  and the adapter reads `authenticatedUser.id` (Test Connection succeeds). The script's output is pending.
- (b) Does the pull request list carry `labels`? The owner reports on 2 December 2026 that this works in the
  app (v0.8.0). The script's output is pending.
- (c) Do the policy evaluations answer with "Code (Read)", and what does the record of a build validation look
  like (status, type id, type name, `isBlocking`)? The owner reports on 2 December 2026 that this works in the
  app (v0.8.0): CI is shown from a build validation. The record's fields and the type id of a status check are
  not recorded; they need the script's output.
- (d) Does the repository list of the organisation carry `isFork`, `isDisabled` and `webUrl` on each entry?
  The owner reports on 2 December 2026 that this works in the app (v0.8.0). The script's output is pending.
- (e) Does the single pull request carry `labels` and a description longer than the list's 400 characters?
  The owner reports on 2 December 2026 that this works in the app (v0.8.0). The script's output is pending.
