#!/bin/sh
# Assembles the project site: the static pages from site/ with the version of the latest release filled
# in, plus the update feed of that release.
# Usage: scripts/build-site.sh <output-dir>
# With GH_TOKEN set (as in CI) the feed is fetched from the latest GitHub release; without a release, or
# without the token, the site is built without a feed.
set -eu
cd "$(dirname "$0")/.."

output="${1:?usage: build-site.sh <output-dir>}"
rm -rf "$output" && mkdir -p "$output"
cp -R site/. "$output/"

# The version shown on the page: the latest release (pre-releases do not count) when it can be asked
# for, otherwise the version in project.yml, which scripts/release.sh sets for every release.
version=""
if command -v gh >/dev/null 2>&1 && [ -n "${GH_TOKEN:-}" ]; then
    version="$(gh release view --repo thorsten/maintenance-watcher --json tagName --jq .tagName 2>/dev/null | sed 's/^v//')" || version=""
fi
[ -n "$version" ] || version="$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"$/\1/p' project.yml | head -n 1)"
printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "site: no usable version: '$version'" >&2; exit 1; }
sed "s/@VERSION@/$version/g" site/index.html >"$output/index.html"
echo "site: version $version"

if command -v gh >/dev/null 2>&1 && [ -n "${GH_TOKEN:-}" ]; then
    if gh release download --repo thorsten/maintenance-watcher --pattern appcast.xml --dir "$output" 2>/dev/null; then
        echo "site: update feed taken from the latest release"
    else
        echo "site: the latest release has no update feed; built without one"
    fi
else
    echo "site: built without an update feed (no GH_TOKEN)"
fi
