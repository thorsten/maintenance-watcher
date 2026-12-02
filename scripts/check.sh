#!/bin/sh
# Runs every check that CI runs. Usage: scripts/check.sh [--core-only]
#   --core-only  only the checks that work without Xcode (for example in a Linux container)
set -eu
cd "$(dirname "$0")/.."

step() { printf '\n==> %s\n' "$1"; }

step "commit-msg hook"
sh scripts/test-commit-msg.sh

step "read-only check"
sh scripts/check-read-only.sh

step "read-only check test"
sh scripts/test-read-only.sh

step "swift test (MaintenanceCore package, warnings are errors)"
swift test --package-path Packages/MaintenanceCore -Xswiftc -warnings-as-errors

if [ "${1:-}" = "--core-only" ]; then
    printf '\nCore checks passed. The app and its UI were NOT built or verified.\n'
    exit 0
fi

step "swift-format"
swift format lint --strict --recursive App AppTests Packages

step "SwiftLint"
swiftlint lint --strict --quiet

step "XcodeGen"
xcodegen generate --quiet

step "xcodebuild: build without warnings, app tests"
xcodebuild \
    -project MaintenanceWatcher.xcodeproj \
    -scheme MaintenanceWatcher \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath build/DerivedData \
    -quiet \
    test

printf '\nAll checks passed.\n'
