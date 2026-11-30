#!/bin/sh
# Writes the Sparkle update feed for one release.
# Usage: scripts/release/appcast.sh <sparkle-bin-dir> <dmg> <version-tag> <output appcast.xml>
#
# The private EdDSA key is read from the environment variable SPARKLE_PRIVATE_KEY and handed to Sparkle's
# generate_appcast on standard input. It is never written to disk, printed or passed as an argument.
set -eu

bin="${1:?usage: appcast.sh <sparkle-bin-dir> <dmg> <version-tag> <output>}"
dmg="${2:?missing dmg}"
tag="${3:?missing version tag}"
output="${4:?missing output file}"
: "${SPARKLE_PRIVATE_KEY:?SPARKLE_PRIVATE_KEY is not set; the update cannot be signed}"

repository="https://github.com/thorsten/maintenance-watcher"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp "$dmg" "$work/"
# Release notes next to the archive, with the same name: generate_appcast embeds them.
notes="$work/$(basename "$dmg" .dmg).md"
"$(dirname "$0")/release-notes.sh" "$tag" >"$notes"
[ -s "$notes" ] || rm -f "$notes"

printf '%s' "$SPARKLE_PRIVATE_KEY" | "$bin/generate_appcast" --ed-key-file - \
    --download-url-prefix "$repository/releases/download/$tag/" \
    --link "https://thorsten.github.io/maintenance-watcher/" \
    --embed-release-notes \
    -o "$work/appcast.xml" "$work"

# The feed is useless without a signature; fail rather than publish one.
grep -q 'sparkle:edSignature=' "$work/appcast.xml" || {
    echo "appcast: the generated feed carries no signature" >&2
    exit 1
}
cp "$work/appcast.xml" "$output"
echo "Wrote $output"
