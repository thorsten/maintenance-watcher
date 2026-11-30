#!/bin/sh
# Packs the app into a disk image with a link to /Applications.
# Usage: scripts/release/package-dmg.sh <app> <dmg>
# With SIGNING_IDENTITY in the environment the image is signed as well.
set -eu

app="${1:?usage: package-dmg.sh <app> <dmg>}"
dmg="${2:?missing dmg path}"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

ditto "$app" "$stage/$(basename "$app")"
ln -s /Applications "$stage/Applications"
rm -f "$dmg"
# APFS with lzfse compression, as Sparkle recommends for update archives.
hdiutil create -volname "Maintenance Watcher" -srcfolder "$stage" -fs APFS -format ULFO -quiet "$dmg"

if [ -n "${SIGNING_IDENTITY:-}" ]; then
    codesign --sign "$SIGNING_IDENTITY" --timestamp "$dmg"
fi
echo "Packed $dmg"
