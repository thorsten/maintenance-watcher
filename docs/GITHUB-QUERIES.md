# GitHub queries

Every request the GitHub adapter sends, recorded as the specification asks. The source of truth is
`Packages/MaintenanceCore/Sources/GitHubAdapter/Queries.swift`; a test fails when this file and the code differ.

All five documents are GraphQL **queries**. There is no mutation, and the adapter has no other request.
GraphQL is read with HTTP POST against the GraphQL endpoint: `https://api.github.com/graphql` for
`github.com`, `https://<host>/api/graphql` for GitHub Enterprise Server.

## Schema check

Every field, argument and enum value below was checked against the live schema of `github.com` by
introspection on 30 November 2026, and each query was run against public repositories.

| Type | Fields used |
| --- | --- |
| `Query` | `viewer`, `search(type, query, first, after)`, `nodes(ids)`, `repository(owner, name)`, `rateLimit` |
| `User` | `login`, `name`, `organizations(first)` |
| `Organization` | `login` |
| `SearchResultItemConnection` | `pageInfo { hasNextPage endCursor }`, `nodes` |
| `PullRequest` | `id`, `number`, `title`, `url`, `body`, `isDraft`, `createdAt`, `updatedAt`, `author { login }`, `headRefName`, `isCrossRepository`, `labels(first)`, `reviewDecision`, `viewerLatestReview { state }`, `mergeable`, `statusCheckRollup { state }`, `commits(first) { nodes { commit { message } } }`, `repository` |
| `Repository` | `name`, `nameWithOwner`, `url`, `isFork`, `isArchived`, `owner { login }`, `vulnerabilityAlerts(states, first)` |
| `RepositoryVulnerabilityAlert` | `dependabotUpdate { pullRequest { number } }` |
| `PullRequest` (agent-prepared only) | `comments(last) { nodes }` |
| `IssueComment` | `author { login }`, `body`, `updatedAt` |
| `RateLimit` | `cost`, `limit`, `remaining`, `resetAt` |

| Enum | Values | Mapped to |
| --- | --- | --- |
| `StatusState` | `SUCCESS`; `FAILURE`, `ERROR`; `PENDING`, `EXPECTED` | passing; failing; pending. No rollup: none |
| `MergeableState` | `MERGEABLE`, `CONFLICTING`, `UNKNOWN` | clean, conflicting, unknown |
| `PullRequestReviewState` (the viewer's latest review) | `APPROVED`, `CHANGES_REQUESTED`; `PENDING`, `COMMENTED`, `DISMISSED` | approved, changes requested; the others fall through to the review decision |
| `PullRequestReviewDecision` | `REVIEW_REQUIRED`; `APPROVED`, `CHANGES_REQUESTED` | review required; the others are none, because another reviewer's decision is not the owner's |
| `SearchType` | `ISSUE` | |
| `RepositoryVulnerabilityAlertState` | `OPEN` | |

## 1. Account and organisations

Sent by the connection test, and at the start of a refresh when the settings name no owners.

```graphql
query Viewer {
  viewer {
    login
    name
    organizations(first: 100) { nodes { login } }
  }
  rateLimit { cost limit remaining resetAt }
}
```

## 2. Open pull requests, step one: candidates

One request per owner and page. The search string is `is:pr is:open archived:false user:<owner>`, or
`is:pr is:open archived:false repo:<owner>/<name> …` for the extra repositories, which share one request.
`archived:false` is left out when archived repositories are included. Pages hold 100 pull requests.

This search asks only for the fields that decide whether a pull request is a dependency update: author,
head branch, labels and title, plus the repository's name and its fork and archive flags. Classification happens on the
client: agent pull requests have a human or app author, so no search qualifier can select them.
`isCrossRepository` says whether the branch is in a fork; the comments of such a pull request are never read,
and its branch name sets no origin: anyone can open a pull request from a fork under a bot's branch name
(ADR 0027). Step two asks for the field again, so that the core decides on the same answer.

```graphql
query Candidates($searchQuery: String!, $first: Int!, $after: String) {
  search(type: ISSUE, query: $searchQuery, first: $first, after: $after) {
    pageInfo { hasNextPage endCursor }
    nodes {
      ... on PullRequest {
        id
        title
        author { login }
        headRefName
        isCrossRepository
        labels(first: 30) { nodes { name } }
        repository { name isFork isArchived owner { login } }
      }
    }
  }
  rateLimit { cost limit remaining resetAt }
}
```

## 3. Open pull requests, step two: details

One request per 25 dependency updates, by id. Up to six requests are in flight at the same time, counted
over everything a refresh reads: details, alerts and comments share that limit.

```graphql
query Details($ids: [ID!]!) {
  nodes(ids: $ids) {
    ... on PullRequest {
      number
      title
      url
      body
      isDraft
      createdAt
      updatedAt
      author { login }
      headRefName
      isCrossRepository
      labels(first: 30) { nodes { name } }
      reviewDecision
      viewerLatestReview { state }
      mergeable
      statusCheckRollup { state }
      commits(first: 5) { nodes { commit { message } } }
      repository { name url owner { login } }
    }
  }
  rateLimit { cost limit remaining resetAt }
}
```

A pull request that was closed between the two steps comes back as `null` and is left out.

## 4. Open Dependabot alerts

One request per 25 repositories, and only for repositories that have at least one update pull request.
The document is generated: one aliased `repository` field per repository, with owner and name passed as
variables. This is the document for two repositories:

```graphql
query SecurityAlerts($owner0: String!, $name0: String!, $owner1: String!, $name1: String!) {
  r0: repository(owner: $owner0, name: $name0) {
    vulnerabilityAlerts(states: OPEN, first: 100) { nodes { dependabotUpdate { pullRequest { number } } } }
  }
  r1: repository(owner: $owner1, name: $name1) {
    vulnerabilityAlerts(states: OPEN, first: 100) { nodes { dependabotUpdate { pullRequest { number } } } }
  }
  rateLimit { cost limit remaining resetAt }
}
```

A repository whose alerts the token cannot read comes back as `null` or with an empty list. The refresh
continues, and the `security` label is the fallback.

## 5. Comments of agent-prepared pull requests

Sent only when step one found agent-prepared pull requests whose branch is in the repository itself
(`isCrossRepository` is false), one request per 25 of them, at the same time as the details. The agent
leaves its status comment there (agent convention, level 2). The fields were checked against the live
schema on 30 November 2026, and the query was run against a public pull request with 100 comments; it
cost one point. `comments(last)` and `isCrossRepository` were checked against the live schema on
1 December 2026; the changed query has not been run against a live pull request.

```graphql
query AgentComments($ids: [ID!]!) {
  nodes(ids: $ids) {
    ... on PullRequest {
      number
      repository { name owner { login } }
      comments(last: 100) { nodes { author { login } body updatedAt } }
    }
  }
  rateLimit { cost limit remaining resetAt }
}
```

Only the newest 100 comments of a pull request are read. The core keeps nothing of them but the status that
the pull request's own author wrote; comments of anyone else are not interpreted. When the request fails,
the refresh continues and the pull request is shown without a status.

## Cost

Every request cost one rate-limit point when recorded (5,000 points per hour). A refresh needs one
request for the account, one per owner and 100 open pull requests, one per 25 updates, one per 25
repositories with updates, and one per 25 agent-prepared pull requests.

Measured against the owner's account on 30 November 2026: three owners, 236 open pull requests, 145
updates in 28 repositories, 14 requests, 14 points, about ten seconds. See ADR 0013.
