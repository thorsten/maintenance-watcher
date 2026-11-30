#!/bin/sh
# Notarises a disk image (or zip) with Apple and staples the ticket to it.
# Usage: scripts/release/notarize.sh <file>
#
# Credentials come from the environment and are never printed:
#   App Store Connect API key:  APPLE_API_KEY (key id), APPLE_API_ISSUER, APPLE_API_PRIVATE_KEY_PATH (.p8 file)
#   or Apple ID:                APPLE_ID, APPLE_PASSWORD (app-specific), APPLE_TEAM_ID
# Exit status 3 means: no credentials, nothing was notarised.
set -eu

file="${1:?usage: notarize.sh <file>}"

if [ -n "${APPLE_API_KEY:-}" ] && [ -n "${APPLE_API_ISSUER:-}" ] && [ -n "${APPLE_API_PRIVATE_KEY_PATH:-}" ]; then
    xcrun notarytool submit "$file" --wait \
        --key "$APPLE_API_PRIVATE_KEY_PATH" --key-id "$APPLE_API_KEY" --issuer "$APPLE_API_ISSUER"
elif [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_PASSWORD:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ]; then
    xcrun notarytool submit "$file" --wait \
        --apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" --team-id "$APPLE_TEAM_ID"
else
    echo "notarize: no credentials in the environment; $file is NOT notarised." >&2
    exit 3
fi

xcrun stapler staple "$file"
xcrun stapler validate "$file"
