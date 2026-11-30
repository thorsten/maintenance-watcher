#!/bin/sh
# Read-only check: the app never writes to a hosting platform.
#
# Fails when the shipped Swift sources contain
#   - a GraphQL mutation or subscription,
#   - an HTTP method other than GET, or
#   - a POST anywhere but in the GraphQL client. GraphQL reads with POST; the client sends only the
#     documents in Queries.swift, and the adapter's ReadOnlyTests prove that all of them are queries.
set -eu
cd "$(dirname "$0")/.."

sources="App/Sources Packages/MaintenanceCore/Sources"
graphql_client="Packages/MaintenanceCore/Sources/GitHubAdapter/GraphQLClient.swift"
failed=0

report() {
    echo "read-only check: $1" >&2
    failed=1
}

# shellcheck disable=SC2086
if grep -rnE --include='*.swift' '^[[:space:]]*(mutation|subscription)([[:space:]({]|$)' $sources; then
    report "found a GraphQL mutation or subscription."
fi
# shellcheck disable=SC2086
if grep -rnE --include='*.swift' '"(PUT|PATCH|DELETE)"' $sources; then
    report "found an HTTP write method."
fi
# shellcheck disable=SC2086
if grep -rnE --include='*.swift' 'httpMethod|"POST"' $sources | grep -v "^$graphql_client:"; then
    report "an HTTP method is set outside the GraphQL client."
fi
if [ "$(grep -c 'httpMethod' "$graphql_client")" != "1" ]; then
    report "the GraphQL client must set the HTTP method exactly once."
fi

[ "$failed" -eq 0 ] || exit 1
echo "read-only check: no write calls found."
