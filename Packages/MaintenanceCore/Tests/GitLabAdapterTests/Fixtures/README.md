# Fixtures

Answers of the GitLab GraphQL API, replayed through a stubbed `URLProtocol`. No test touches the network.

Recorded on 1 December 2026 without a token against `https://gitlab.com/api/graphql`, with the adapter's own
query documents, against public projects:

- `merge-requests.json`: the answer to `MergeRequests` for two projects, recorded with `first: 20`,
  `gitlab-org/frontend/renovate-gitlab-bot` (`p0`, a project in a subgroup) and `gitlab-org/gitlab-runner`
  (`p1`, which has a next page). The tests replay it for a request with `first: 50`, the adapter's page size.
  The stub answers whatever was asked, and the shape of the answer does not depend on `first`; only the
  number of entries and `hasNextPage` would, and the tests read those from the fixture as it is.
- `notes.json`: the answer to `Notes` for merge request 8026 of `gitlab-org/gitlab-runner`.
- `projects-page-1.json`, `projects-page-2.json`: two consecutive pages of two projects each. Without a
  token `membership: true` returns no project, so these were recorded with the same fields and
  `fullPaths: [...]` in place of `membership: true`. Page 1 holds a fork, page 2 an archived project.

Edited after recording:

- Every person's user name (authors, reviewers, approvers, and a branch named after its author) was replaced
  with an invented one, `person-one` to `person-five`, the same person with the same name across all files.
  Bot and service accounts keep their names. No display name, avatar, email or profile link was recorded.
- `merge-requests.json`: to make it small, two merge requests of `p0` and four of `p1` kept; every
  description cut after its first lines.
- `notes.json`: to make it small, two of 23 notes kept (one by the Renovate bot, one system note), the
  first one's body cut.

Written by hand, following GitLab's schema, because no public data shows these cases on demand:

- `merge-requests.json`, in `p0`: merge request 9001, approved by the account `watch-owner`, which also
  requested changes as a reviewer, with a `null` entry among its labels; merge request 9002, with changes
  requested by `watch-owner`, a deleted author, no description, no pipeline and a mergeability check still
  running; an entry whose `iid` is a number, which does not decode; a `null` entry.
- `notes.json`: the agent's status note, a note by a deleted account, and a note without a timestamp,
  which does not decode.
- `current-user.json`: without a token `currentUser` is `null`; the account is invented.
- `error-missing-field.json`: the validation error for a field that does not exist on the type.
- `error-complexity.json`: the error for a query above the complexity limit.

No fixture contains a token.
