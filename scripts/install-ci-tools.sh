#!/bin/sh
# Installs SwiftLint and XcodeGen for a CI run, in fixed versions with checked checksums.
#
# The workflows used `brew install`, which takes whatever version Homebrew has that day. A release must not
# depend on that: both tools run before the app is signed. To change a version, change it here together with
# the checksum of its release archive (`shasum -a 256 <archive>`).
#
# Usage: scripts/install-ci-tools.sh <directory>
# The tools land in <directory>; their paths are added to $GITHUB_PATH when it is set, and printed.
set -eu

SWIFTLINT_VERSION="0.65.1"
SWIFTLINT_SHA256="c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0"
XCODEGEN_VERSION="2.46.0"
XCODEGEN_SHA256="4d9e34b62172d645eed6457cac13fc222569974098ef4ee9c3368bedf0196806"

target="${1:?Usage: scripts/install-ci-tools.sh <directory>}"
mkdir -p "$target"
target="$(cd "$target" && pwd)"

fetch() {
    # fetch <url> <sha256> <file>
    curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 --output "$3" "$1"
    echo "$2  $3" | shasum -a 256 -c - > /dev/null || {
        echo "Checksum mismatch for $1" >&2
        exit 1
    }
}

fetch "https://github.com/realm/SwiftLint/releases/download/$SWIFTLINT_VERSION/portable_swiftlint.zip" \
    "$SWIFTLINT_SHA256" "$target/swiftlint.zip"
mkdir -p "$target/swiftlint"
unzip -q -o "$target/swiftlint.zip" -d "$target/swiftlint"

# XcodeGen finds its setting presets next to its binary, in ../share; the archive keeps that layout.
fetch "https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip" \
    "$XCODEGEN_SHA256" "$target/xcodegen.zip"
unzip -q -o "$target/xcodegen.zip" -d "$target"

rm -f "$target/swiftlint.zip" "$target/xcodegen.zip"

for directory in "$target/swiftlint" "$target/xcodegen/bin"; do
    echo "$directory"
    if [ -n "${GITHUB_PATH:-}" ]; then echo "$directory" >> "$GITHUB_PATH"; fi
done
