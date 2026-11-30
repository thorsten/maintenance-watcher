#!/bin/sh
# Prints the section of CHANGELOG.md for one version, without its heading.
# Usage: scripts/release/release-notes.sh <version, for example v1.2.3>
set -eu
cd "$(dirname "$0")/../.."

version="${1:?usage: release-notes.sh <version>}"
awk -v heading="## $version " '
    index($0, heading) == 1 { found = 1; next }
    found && /^## / { exit }
    found { print }
' CHANGELOG.md | sed -e '/./,$!d'
