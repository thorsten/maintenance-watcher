#!/bin/sh
# Assembles the project site: the static pages from site/ plus the update feed of the latest release.
# Usage: scripts/build-site.sh <output-dir>
# With GH_TOKEN set (as in CI) the feed is fetched from the latest GitHub release; without a release, or
# without the token, the site is built without a feed.
set -eu
cd "$(dirname "$0")/.."

output="${1:?usage: build-site.sh <output-dir>}"
rm -rf "$output" && mkdir -p "$output"
cp -R site/. "$output/"

if command -v gh >/dev/null 2>&1 && [ -n "${GH_TOKEN:-}" ]; then
    if gh release download --repo thorsten/maintenance-watcher --pattern appcast.xml --dir "$output" 2>/dev/null; then
        echo "site: update feed taken from the latest release"
    else
        echo "site: the latest release has no update feed; built without one"
    fi
else
    echo "site: built without an update feed (no GH_TOKEN)"
fi
