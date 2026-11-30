# GitHub queries

Every request the GitHub adapter sends, recorded as the specification asks. The source of truth is
`Packages/MaintenanceCore/Sources/GitHubAdapter/Queries.swift`; a test fails when this file and the code differ.

All three documents are GraphQL **queries**. There is no mutation, and the adapter has no other request.
GraphQL is read with HTTP POST against the GraphQL endpoint: `https://api.github.com/graphql` for
`github.com`, `https://<host>/api/graphql` for GitHub Enterprise Server.

## Schema check

Every field, argument and enum value below was checked against the live schema of `github.com` by
introspection on 30 November 2026, and each query was run against public repositories.

| Type | Fields used |
| --- | --- |
| `Query` | `viewer`, `search(type, query, first, after)`, `repository(owner, name)`, `rateLimit` |
| `User` | `login`, `name`, `organizations(first)` |
| `Organization` | `login` |
| `SearchResultItemConnection` | `pageInfo { hasNextPage endCursor }`, `nodes` |
| `PullRequest` | `number`, `title`, `url`, `body`, `isDraft`, `createdAt`, `updatedAt`, `author { login }`, `headRefName`, `labels(first)`, `reviewDecision`, `viewerLatestReview { state }`, `mergeable`, `statusCheckRollup { state }`, `commits(first) { nodes { commit { message } } }`, `repository` |
| `Repository` | `name`, `nameWithOwner`, `url`, `isFork`, `isArchived`, `owner { login }`, `vulnerabilityAlerts(states, first)` |
| `RepositoryVulnerabilityAlert` | `dependabotUpdate { pullRequest { number } }` |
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

## 2. Open pull requests

One request per owner and page. The search string is `is:pr is:open archived:false user:<owner>`, or
`is:pr is:open archived:false repo:<owner>/<name> …` for the extra repositories, which share one request.
`archived:false` is left out when archived repositories are included. Pages hold 50 pull requests.

Classification happens on the client: agent pull requests have a human or app author, so no search
qualifier can select them.

```graphql
query UpdatePullRequests($searchQuery: String!, $first: Int!, $after: String) {
  search(type: ISSUE, query: $searchQuery, first: $first, after: $after) {
    pageInfo { hasNextPage endCursor }
    nodes {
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
        labels(first: 30) { nodes { name } }
        reviewDecision
        viewerLatestReview { state }
        mergeable
        statusCheckRollup { state }
        commits(first: 5) { nodes { commit { message } } }
        repository { name nameWithOwner url isFork isArchived owner { login } }
      }
    }
  }
  rateLimit { cost limit remaining resetAt }
}
```

## 3. Open Dependabot alerts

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

## Cost

A refresh for an account with two organisations and updates in three repositories is seven requests:
one for the account, one search page per owner, one for the alerts. Each cost one rate-limit point when
recorded (5,000 points per hour).

Measured against the owner's account on 30 November 2026: three owners, 204 open pull requests, ten
requests, ten points, 29 seconds. Up to four owners are searched at the same time.
