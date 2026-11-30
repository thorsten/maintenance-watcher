#!/bin/sh
# Prints the Homebrew cask for a release.
# Usage: scripts/release/render-cask.sh <version> <sha256-of-the-dmg>
set -eu

version="${1:?usage: render-cask.sh <version> <sha256>}"
sha256="${2:?missing sha256}"

cat <<CASK
cask "maintenance-watcher" do
  version "$version"
  sha256 "$sha256"

  url "https://github.com/thorsten/maintenance-watcher/releases/download/v#{version}/MaintenanceWatcher-#{version}.dmg"
  name "Maintenance Watcher"
  desc "Menu bar app that shows open dependency-update pull requests"
  homepage "https://thorsten.github.io/maintenance-watcher/"

  livecheck do
    url "https://thorsten.github.io/maintenance-watcher/appcast.xml"
    strategy :sparkle
  end

  # The app updates itself with Sparkle; Homebrew leaves it alone.
  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :tahoe

  app "Maintenance Watcher.app"

  zap trash: [
    "~/Library/Application Support/info.rinne.maintenance-watcher",
    "~/Library/Caches/info.rinne.maintenance-watcher",
    "~/Library/Logs/info.rinne.maintenance-watcher",
    "~/Library/Preferences/info.rinne.maintenance-watcher.plist",
  ]
end
CASK
