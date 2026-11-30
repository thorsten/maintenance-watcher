#!/bin/sh
# Table test for scripts/hooks/commit-msg.
set -eu
cd "$(dirname "$0")/.."

hook=scripts/hooks/commit-msg
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
failures=0

expect() {
    want="$1"
    message="$2"
    printf '%s\n' "$message" >"$tmp"
    if sh "$hook" "$tmp" 2>/dev/null; then got=accept; else got=reject; fi
    if [ "$got" != "$want" ]; then
        echo "FAIL: expected $want, got $got: $message"
        failures=$((failures + 1))
    fi
}

expect accept "feat: add counter"
expect accept "feat(core): add counter"
expect accept "fix(app)!: drop old setting"
expect accept "chore(deps): bump actions/checkout from 6 to 7"
expect accept "Merge branch 'main' into feature"
expect accept 'Revert "feat: add counter"'
expect reject "add counter"
expect reject "Feat: add counter"
expect reject "feat add counter"
expect reject "feat:add counter"
expect reject "feat: "
expect reject "feature: add counter"
expect reject "feat: add counter."
expect reject "feat: this subject is far too long to be a readable one-line summary of a change"

if [ "$failures" -gt 0 ]; then
    echo "$failures commit-msg case(s) failed."
    exit 1
fi
echo "commit-msg: all cases pass."
