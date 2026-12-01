# Fixtures

Answers of the GitLab GraphQL API, replayed through a stubbed `URLProtocol`. No test touches the network.

Written by hand, following the error shapes GitLab documents for its GraphQL API:

- `error-missing-field.json`: the validation error for a field that does not exist on the type.
- `error-complexity.json`: the error for a query above the complexity limit.

No fixture contains a token.
