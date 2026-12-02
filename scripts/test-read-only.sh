#!/bin/sh
# Test for scripts/check-read-only.sh: it passes on the shipped sources and fails when the Azure DevOps adapter
# gets a method, a body or a second place that sends requests, or when the shared support code sends or sets a method, or when a body is set outside the GraphQL clients.
set -eu
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

mkdir -p "$work/scripts" "$work/Packages/MaintenanceCore"
cp scripts/check-read-only.sh "$work/scripts/"
mkdir -p "$work/App"
cp -R App/Sources "$work/App/"
cp -R Packages/MaintenanceCore/Sources "$work/Packages/MaintenanceCore/"

azure="Packages/MaintenanceCore/Sources/AzureDevOpsAdapter"
support="Packages/MaintenanceCore/Sources/AdapterSupport"
core="Packages/MaintenanceCore/Sources/MaintenanceCore"

run_check() { (cd "$work" && sh scripts/check-read-only.sh >/dev/null 2>&1); }

expect_pass() {
    if run_check; then return; fi
    echo "FAIL: the check rejects the unchanged sources"
    failures=$((failures + 1))
}

# Appends a line to a file of the Azure target, expects the check to fail, then restores the target.
expect_fail() {
    description="$1"
    file="$2"
    line="$3"
    printf '%s\n' "$line" >>"$work/$azure/$file"
    if run_check; then
        echo "FAIL: the check accepts $description"
        failures=$((failures + 1))
    fi
    restore
}

restore() {
    rm -rf "$work/$azure"
    cp -R "$azure" "$work/$azure"
}

# Adds a file to a source folder, expects the check to fail, then removes the file.
expect_new_file_fail() {
    description="$1"
    folder="$2"
    line="$3"
    printf '%s\n' "$line" >"$work/$folder/Extra.swift"
    if run_check; then
        echo "FAIL: the check accepts $description"
        failures=$((failures + 1))
    fi
    rm -f "$work/$folder/Extra.swift"
}

# The same for a new file in the shared support target.
expect_support_fail() { expect_new_file_fail "$1" "$support" "$2"; }

expect_pass
expect_fail "an HTTP method in the Azure DevOps adapter" RESTClient.swift 'let method = "x"; request.httpMethod = "POST"'
expect_fail "a request body in the Azure DevOps adapter" Endpoint.swift 'let body = request.httpBody = Data()'
expect_fail "a second sender in the Azure DevOps adapter" Extra.swift 'let sent = try await session.data(for: request)'
expect_support_fail "a sending call in the shared support code" 'let (data, _) = try await session.data(for: request)'
expect_support_fail "an HTTP method in the shared support code" 'request.httpMethod = "POST"'
expect_support_fail "a request body in the shared support code" 'request.httpBody = Data()'
expect_new_file_fail "a request body in the core" "$core" 'request.httpBody = Data()'
expect_pass

if [ "$failures" -gt 0 ]; then
    echo "$failures read-only case(s) failed."
    exit 1
fi
echo "read-only: all cases pass."
