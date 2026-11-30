#!/bin/sh
# Builds the release app.
# Usage: scripts/release/build-app.sh <version> <build-number> <output-dir>
#
# With SIGNING_IDENTITY and TEAM_ID in the environment the app is signed with that Developer ID identity
# and the hardened runtime, through Xcode's archive and export, which also signs Sparkle's helpers.
# Without them the app is signed ad hoc and is NOT fit for distribution. This script never creates,
# prints or stores a key or certificate; the identity must already be in a keychain.
set -eu
cd "$(dirname "$0")/../.."

version="${1:?usage: build-app.sh <version> <build-number> <output-dir>}"
build="${2:?missing build number}"
output="${3:?missing output directory}"
work="build/release"
archive="$work/MaintenanceWatcher.xcarchive"

rm -rf "$work" && mkdir -p "$work" "$output"
xcodegen generate --quiet

if [ -n "${SIGNING_IDENTITY:-}" ] && [ -n "${TEAM_ID:-}" ]; then
    echo "==> Building signed: Developer ID, hardened runtime"
    xcodebuild archive \
        -project MaintenanceWatcher.xcodeproj -scheme MaintenanceWatcher -configuration Release \
        -destination 'generic/platform=macOS' -archivePath "$archive" -derivedDataPath "$work/DerivedData" -quiet \
        MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" \
        CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGNING_IDENTITY" DEVELOPMENT_TEAM="$TEAM_ID" \
        OTHER_CODE_SIGN_FLAGS=--timestamp

    cat >"$work/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>developer-id</string>
	<key>signingStyle</key>
	<string>manual</string>
	<key>teamID</key>
	<string>$TEAM_ID</string>
	<key>signingCertificate</key>
	<string>$SIGNING_IDENTITY</string>
</dict>
</plist>
PLIST
    xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/export" \
        -exportOptionsPlist "$work/ExportOptions.plist" -quiet
    app="$work/export/Maintenance Watcher.app"
    codesign --verify --strict --verbose=2 "$app"
else
    echo "==> Building UNSIGNED: no signing identity given. Not fit for distribution."
    # Under an ad hoc signature the hardened runtime's library validation would keep Sparkle from loading.
    xcodebuild archive \
        -project MaintenanceWatcher.xcodeproj -scheme MaintenanceWatcher -configuration Release \
        -destination 'generic/platform=macOS' -archivePath "$archive" -derivedDataPath "$work/DerivedData" -quiet \
        MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" \
        CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO
    app="$archive/Products/Applications/Maintenance Watcher.app"
fi

rm -rf "$output/Maintenance Watcher.app"
# ditto keeps symbolic links and permissions, which the framework's signature depends on.
ditto "$app" "$output/Maintenance Watcher.app"
echo "Built $output/Maintenance Watcher.app (version $version, build $build)"
