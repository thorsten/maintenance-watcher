#!/bin/sh
# Read-only check: the app never writes to a hosting platform.
#
# Fails when the shipped Swift sources contain
#   - a GraphQL mutation or subscription,
#   - an HTTP method other than GET,
#   - a POST anywhere but in the GraphQL clients (one per adapter). GraphQL reads with POST; a client sends
#     only the documents in its Queries.swift, and the adapter's ReadOnlyTests prove that all of them are queries,
#   - a method, a body or an upload in the Azure DevOps adapter, which reads with GET only,
#   - a request body anywhere but in the two GraphQL clients (the rule covers the shared support code and the core),
#   - a network request anywhere but in the GraphQL clients and the Azure DevOps REST client, or Sparkle anywhere
#     but in the updater,
#   - a started process anywhere but in the GitHub CLI lookup.
set -eu
cd "$(dirname "$0")/.."

sources="App/Sources Packages/MaintenanceCore/Sources"
graphql_clients="Packages/MaintenanceCore/Sources/GitHubAdapter/GraphQLClient.swift
Packages/MaintenanceCore/Sources/GitLabAdapter/GraphQLClient.swift"
# Matches a line that starts with one of the client paths, as grep -n prints it.
not_client_pattern="^($(echo "$graphql_clients" | paste -sd"|" -)):"
# The files that may send a request: the GraphQL clients and the Azure DevOps REST client (GET only).
request_senders="$graphql_clients
Packages/MaintenanceCore/Sources/AzureDevOpsAdapter/RESTClient.swift"
not_sender_pattern="^($(echo "$request_senders" | paste -sd"|" -)):"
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
if grep -rnE --include='*.swift' 'httpMethod|"POST"' $sources | grep -vE "$not_client_pattern"; then
    report "an HTTP method is set outside the GraphQL clients."
fi
for client in $graphql_clients; do
    if [ "$(grep -c 'httpMethod' "$client")" != "1" ]; then
        report "$client must set the HTTP method exactly once."
    fi
done

# A request body is set only by the GraphQL clients.
# shellcheck disable=SC2086
if grep -rnE --include='*.swift' 'httpBody' $sources | grep -vE "$not_client_pattern"; then
    report "a request body is set outside the GraphQL clients."
fi

# The Azure DevOps adapter sets no method and sends no body: its requests are GET.
if grep -rnE --include='*.swift' 'httpMethod|httpBody|"(POST|PUT|PATCH|DELETE)"|\.upload\(|uploadTask' \
    Packages/MaintenanceCore/Sources/AzureDevOpsAdapter; then
    report "the Azure DevOps adapter can only read: no method, no body."
fi

# Requests leave the app in exactly three places: the GraphQL clients, the Azure DevOps REST client, and Sparkle
# for update checks.
# shellcheck disable=SC2086
if grep -rnE --include='*.swift' '\.(data|bytes|upload|download)\((for|from):|\.(dataTask|uploadTask|downloadTask|webSocketTask)\(' $sources \
    | grep -vE "$not_sender_pattern"; then
    report "a network request is sent outside the GraphQL clients and the Azure DevOps REST client."
fi
# shellcheck disable=SC2086
if grep -rlE --include='*.swift' '^import Sparkle' $sources | grep -v '^App/Sources/Services/Updater.swift$'; then
    report "Sparkle is used outside the updater."
fi
# The app starts no process other than gh.
# shellcheck disable=SC2086
if grep -rlE --include='*.swift' 'Process\(\)|NSTask|posix_spawn|NSAppleScript|osascript' $sources \
    | grep -v '^App/Sources/GitHubCLI.swift$'; then
    report "a process is started outside the GitHub CLI lookup."
fi

[ "$failed" -eq 0 ] || exit 1
echo "read-only check: no write calls found."
