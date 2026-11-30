#!/bin/sh
# Prints the changelog, generated from the commit history. CHANGELOG.md is this output and is never
# edited by hand.
# Usage: scripts/changelog.sh [--next <version>]
#   --next v1.2.3   list the commits since the last tag under this version (used before tagging)
# Only features, fixes and performance changes are listed; a "!" marks a breaking change.
set -eu
cd "$(dirname "$0")/.."

next=""
if [ "${1:-}" = "--next" ]; then
    next="${2:?--next needs a version}"
fi

section() { # <title> <git range> <date>
    commits="$(git log --no-merges --format='%s|%h' "$2" | grep -E '^(feat|fix|perf)(\([^)]*\))?!?: ' || true)"
    [ -n "$commits" ] || return 0
    printf '\n## %s (%s)\n' "$1" "$3"
    for kind in feat fix perf; do
        case "$kind" in
            feat) title="Features" ;;
            fix) title="Fixes" ;;
            perf) title="Performance" ;;
        esac
        lines="$(printf '%s\n' "$commits" | grep -E "^$kind(\([^)]*\))?!?: " || true)"
        [ -n "$lines" ] || continue
        printf '\n### %s\n\n' "$title"
        printf '%s\n' "$lines" | sed -E \
            -e "s/^$kind\(([^)]*)\)(!?): (.*)\|([0-9a-f]+)\$/- **\1\2:** \3 (\4)/" \
            -e "s/^$kind(!?): (.*)\|([0-9a-f]+)\$/- \2 (\3)/"
    done
}

echo "# Changelog"
echo
echo "Generated from the commit history by \`scripts/changelog.sh\`. Do not edit by hand."

tags="$(git tag --list 'v*' --sort=-v:refname)"
newest="$(printf '%s\n' "$tags" | head -n 1)"
if [ -n "$next" ]; then
    range="HEAD"
    [ -z "$newest" ] || range="$newest..HEAD"
    section "$next" "$range" "$(date +%Y-%m-%d)"
fi

previous=""
for tag in $tags; do
    if [ -n "$previous" ]; then
        section "$previous" "$tag..$previous" "$(git log -1 --format=%cs "$previous")"
    fi
    previous="$tag"
done
if [ -n "$previous" ]; then
    section "$previous" "$previous" "$(git log -1 --format=%cs "$previous")"
fi
