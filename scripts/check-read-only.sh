#!/bin/sh
# Read-only check: fails when the shipped Swift sources contain a GraphQL mutation
# or an HTTP method other than GET. The app never writes to a hosting platform.
# This is a first, coarse version; milestone M5 completes it (docs/SPEC.md, "Testing").
set -eu
cd "$(dirname "$0")/.."

sources="App/Sources Packages/MaintenanceCore/Sources"
pattern='(^|[^A-Za-z_])mutation([^A-Za-z_]|$)|httpMethod|"(POST|PUT|PATCH|DELETE)"'

# shellcheck disable=SC2086
if grep -rnE --include='*.swift' "$pattern" $sources; then
    echo "read-only check: found a possible write call (see lines above)." >&2
    exit 1
fi
echo "read-only check: no write calls found."
