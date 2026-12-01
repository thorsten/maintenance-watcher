# GitLab queries

Every request the GitLab adapter sends, recorded as the specification asks. The source of truth is
`Packages/MaintenanceCore/Sources/GitLabAdapter/Queries.swift`; a test fails when this file and the code differ.

All four documents are GraphQL **queries**. There is no mutation, and the adapter has no other request.
GraphQL is read with HTTP POST against `https://<host>/api/graphql`. Project paths and merge request iids
travel as GraphQL variables, never inside a document.

## Schema check

GitLab 18.0 Community Edition is the lowest version and edition supported. The reference documentation does
not tell the editions apart, so every field, argument and enum value below was looked up on 1 December 2026
in GitLab's public source at tag `v18.0.0-ee`, outside the `ee/` directory
(`https://gitlab.com/gitlab-org/gitlab/-/raw/v18.0.0-ee/<path>`). None of them is marked as an experiment.
gitlab.com runs a newer Enterprise Edition; that a query runs there proves nothing about 18.0 CE.

| Type | Fields and arguments used | Defined in |
| --- | --- | --- |
| `Query` | `currentUser` | `app/graphql/types/query_type.rb` |
| `Query` | `project(fullPath: ID!)` | `app/graphql/types/query_type.rb`, `app/graphql/resolvers/project_resolver.rb`, `app/graphql/resolvers/full_path_resolver.rb` |
| `Query` | `projects(membership, first, after)` | `app/graphql/types/query_type.rb`, `app/graphql/resolvers/projects_resolver.rb`, `app/graphql/resolvers/concerns/project_search_arguments.rb` (`membership`) |
| `CurrentUser`, `UserCore`, `MergeRequestAuthor`, `MergeRequestReviewer` | `username`, `name` | `app/graphql/types/user_interface.rb`, implemented by `app/graphql/types/user_type.rb`; `current_user_type.rb`, `merge_requests/author_type.rb` and `merge_requests/reviewer_type.rb` inherit from it |
| `Project` | `fullPath`, `webUrl`, `archived`, `isForked`, `mergeRequests` | `app/graphql/types/project_type.rb` |
| `Project.mergeRequests` | `state`, `iids`, `first`, `after` | `app/graphql/resolvers/project_merge_requests_resolver.rb`, `app/graphql/resolvers/merge_requests_resolver.rb` |
| `MergeRequest` | `iid`, `title`, `description`, `webUrl`, `createdAt`, `updatedAt`, `draft`, `sourceBranch`, `sourceProjectId`, `targetProjectId`, `author`, `labels`, `headPipeline`, `approved`, `approvedBy`, `conflicts`, `detailedMergeStatus`, `reviewers` | `app/graphql/types/merge_request_type.rb` |
| `MergeRequest` | `notes` | `app/graphql/types/notes/noteable_interface.rb`, `app/graphql/resolvers/noteable/notes_resolver.rb` |
| `MergeRequestReviewer` | `mergeRequestInteraction` | `app/graphql/types/merge_requests/reviewer_type.rb`, `app/graphql/types/merge_requests/interacts_with_merge_request.rb` |
| `UserMergeRequestInteraction` | `reviewState` | `app/graphql/types/user_merge_request_interaction_type.rb` |
| `Label` | `title` | `app/graphql/types/label_type.rb`, `app/graphql/types/label_interface.rb` |
| `Pipeline` | `status` | `app/graphql/types/ci/pipeline_type.rb` |
| `Note` | `author`, `body`, `updatedAt` | `app/graphql/types/notes/base_note_interface.rb` |
| `Note` | `system` | `app/graphql/types/notes/note_type.rb` |

| Enum | Values | Mapped to | Defined in |
| --- | --- | --- | --- |
| `MergeRequestState` | `opened` | | `app/graphql/types/merge_request_state_enum.rb`, `app/graphql/types/issuable_state_enum.rb` |
| `PipelineStatusEnum` | `SUCCESS`; `FAILED`; `CREATED`, `WAITING_FOR_RESOURCE`, `PREPARING`, `WAITING_FOR_CALLBACK`, `PENDING`, `RUNNING`, `MANUAL`, `SCHEDULED`, `CANCELING`; `CANCELED`, `SKIPPED` | passing; failing; pending; none. No pipeline or an unknown value: none | `app/graphql/types/ci/pipeline_status_enum.rb` |
| `MergeRequestReviewState` | `REQUESTED_CHANGES`; `UNREVIEWED`, `REVIEWED`, `APPROVED`, `UNAPPROVED`, `REVIEW_STARTED` | changes requested, when it is the account's own state; the others are not read | `app/graphql/types/merge_request_review_state_enum.rb` |
| `DetailedMergeStatus` | `CHECKING`, `UNCHECKED`, `PREPARING` | with `conflicts` false: unknown, GitLab has not checked yet | `app/graphql/types/merge_requests/detailed_merge_status_enum.rb` |

`approvalsLeft` is not used: it is not defined outside `ee/`.

## 1. Account

Sent by the connection test and at the start of a refresh. Without a valid token `currentUser` is `null`.

```graphql
query CurrentUser {
  currentUser { username name }
}
```

## 2. Member projects

One request per 100 projects. `membership: true` returns the projects the account is a member of, directly
or through a group. Forks and archived projects come back too; the adapter decides about them.

```graphql
query Projects($first: Int!, $after: String) {
  projects(membership: true, first: $first, after: $after) {
    pageInfo { hasNextPage endCursor }
    nodes { fullPath webUrl archived isForked }
  }
}
```

## 3. Open merge requests

One request per two projects and page of 50 open merge requests. The document is generated: one aliased
`project` field per project, with its path and its page cursor passed as variables. The project's own fields
come along, so an extra repository that is not in the membership list needs no request of its own. A
project that has more pages is asked again with its `endCursor`; the others are left out of that request.
This is the document for two projects:

```graphql
query MergeRequests($path0: ID!, $path1: ID!, $first: Int!, $after0: String, $after1: String) {
  p0: project(fullPath: $path0) {
    fullPath
    webUrl
    archived
    isForked
    mergeRequests(state: opened, first: $first, after: $after0) {
      pageInfo { hasNextPage endCursor }
      nodes {
        iid
        title
        description
        webUrl
        createdAt
        updatedAt
        draft
        sourceBranch
        sourceProjectId
        targetProjectId
        author { username }
        labels(first: 30) { nodes { title } }
        headPipeline { status }
        approved
        approvedBy(first: 20) { nodes { username } }
        conflicts
        detailedMergeStatus
        reviewers(first: 20) { nodes { username mergeRequestInteraction { reviewState } } }
      }
    }
  }
  p1: project(fullPath: $path1) {
    fullPath
    webUrl
    archived
    isForked
    mergeRequests(state: opened, first: $first, after: $after1) {
      pageInfo { hasNextPage endCursor }
      nodes {
        iid
        title
        description
        webUrl
        createdAt
        updatedAt
        draft
        sourceBranch
        sourceProjectId
        targetProjectId
        author { username }
        labels(first: 30) { nodes { title } }
        headPipeline { status }
        approved
        approvedBy(first: 20) { nodes { username } }
        conflicts
        detailedMergeStatus
        reviewers(first: 20) { nodes { username mergeRequestInteraction { reviewState } } }
      }
    }
  }
}
```

A project the token cannot read comes back as `null` and is left out. A merge request entry that cannot be
read is skipped; the rest of the page is kept. All fields are in one document: the complexity allows it
(below), so there is no separate light document for the origin rules.

## 4. Notes of agent-prepared merge requests

Sent only for agent-prepared merge requests whose source branch is in the project itself, one request per
project and 50 merge requests, by iid; `$first` is the number of iids. `$iids` is non-null in the
document, although the argument (`[String]`, optional) is not: a request without iids fails instead of reading
the notes of any merge request. The agent leaves its status note
there (agent convention, level 2).

```graphql
query Notes($path: ID!, $iids: [String!]!, $first: Int!) {
  project(fullPath: $path) {
    mergeRequests(iids: $iids, first: $first) {
      nodes {
        iid
        notes(last: 100) { nodes { author { username } body updatedAt system } }
      }
    }
  }
}
```

Only the newest 100 notes of a merge request are read. System notes ("assigned to", "changed the
description") are left out. When the request fails, the refresh continues and the merge request is shown
without a status.

## Complexity

GitLab refuses a query whose complexity is above its limit. In GitLab 18.0 the limit is 200 for an anonymous
request and 250 with a token (`app/graphql/gitlab_schema.rb`: `DEFAULT_MAX_COMPLEXITY`,
`AUTHENTICATED_MAX_COMPLEXITY`). The page sizes keep every document under 200, so it also fits an instance
whose limit is lower for any reason. The score depends on the document and its page-size variables only,
not on the data.

Measured on 1 December 2026 by sending each document above, with `queryComplexity { score limit }` added,
without a token to `https://gitlab.com/api/graphql`, against the public projects
`gitlab-org/frontend/renovate-gitlab-bot` and `gitlab-org/gitlab-runner`:

| Document | Variables | Score |
| --- | --- | --- |
| `CurrentUser` | | 6 |
| `Projects` | `first: 20` | 13 |
| `Projects` | `first: 100` | 21 |
| `MergeRequests`, one project | `first: 20` / `50` / `100` | 60 / 74 / 96 |
| `MergeRequests`, two projects | `first: 20` / `50` / `100` | 117 / 145 / 189 |
| `MergeRequests`, three projects | `first: 20` / `50` / `100` | 174 / 216 / 282 |
| `MergeRequests`, four projects | `first: 20` / `50` / `100` | 231 / 287 / 375 |
| `Notes` | `first: 1` / `20` / `50` / `100` | 22 / 40 / 67 / 112 |

The page sizes inside a merge request (`labels`, `approvedBy`, `reviewers`) do not change the score; each
project adds about 57 points at 20 merge requests per page and 71 at 50. Of the merge request fields,
`reviewers` costs 10 points per project, `labels` 8, `headPipeline` and `approvedBy` 2 or 3 each.

The adapter uses two projects and 50 merge requests per document (145), 100 projects per page (21) and 50
merge requests per notes request (67). Three projects per document fit only with 20 merge requests per page
(174), which leaves little room should a later GitLab version count a field higher.
