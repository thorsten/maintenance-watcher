# Fixtures

Answers of the GitHub GraphQL API, replayed through a stubbed `URLProtocol`. No test touches the network.

Recorded on 30 November 2026 with the adapter's own query documents, against public repositories:

- `candidates-page-1.json` to `candidates-page-3.json`: three consecutive pages of five pull requests each
  from the light search `is:pr is:open archived:false repo:openedx/api-doc-tools repo:Apes-HDF/EBS
  repo:webdevops/helm-azure-tpl repo:vuejs/core`. Fourteen are Dependabot updates, one is a pull request
  by a person that must not be shown.
- `details.json`: the details of those fourteen updates, fetched by id.
- `error-bad-credentials.json`: the body of a real HTTP 401 answer to a request with an invalid token.

Edited after recording:

- `details.json`: in every pull request body the `<details>…</details>` blocks were removed (third-party
  release notes).
- `candidates-page-3.json`: `hasNextPage` was set to `false` so that the recording ends there.
- `viewer.json`: recorded shape, with the account replaced by `octocat` and two invented organisations.

Written by hand, following GitHub's documented shapes, because they cannot be recorded on demand:

- `candidates-empty.json`, `alerts-none.json`, `alerts-linked.json`
- `agent-comments.json`: the comments of one pull request, in the shape that the `AgentComments` query
  returned on 30 November 2026 for a public pull request. The comments are invented: one by a person, the
  agent's status comment, a deleted comment slot, and status comments by a deleted account and by a stranger
  that must not count.
- `error-rate-limited.json`, `error-secondary-rate-limit.json`, `error-without-data.json`

No fixture contains a token.
