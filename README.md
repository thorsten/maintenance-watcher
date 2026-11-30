# Maintenance Watcher

A read-only macOS menu bar app that shows every open dependency-update pull request across your repositories, and how many of them wait for your review.

> **Status: milestone M4 (settings and notifications).** The app is feature-complete for daily use: counter and grouped list, filters, ignore list, settings, an own token in the keychain, notifications, launch at login, diagnostics, English and German. What is missing for v1.0 is release quality: a signed and notarised build, automatic updates, the Homebrew cask and the website. Until then you build it yourself.

## What it does

- One number in the menu bar: update pull requests that need your review.
- One list: all open update pull requests, grouped by repository, with update type, CI status, age and origin (Dependabot, Renovate, maintenance agent).
- A notification when a security update arrives or CI turns red on an update pull request.

The full specification is in [docs/SPEC.md](docs/SPEC.md).

## Read-only and privacy

Maintenance Watcher never writes to a hosting platform: no approving, merging, closing or commenting. Every action is a link that opens the pull request in your browser. The adapter contract has no write methods, and a check in CI fails if a write call appears in the code.

No telemetry, no server component. The app will talk to the configured hosting platform and to GitHub for update checks, and to nothing else.

## Requirements

- macOS 26 or later on Apple silicon.

## Install

Not available yet. Signed releases, automatic updates and a Homebrew cask are planned for v1.0 (milestone M5).

## Development

Needs Xcode, [SwiftLint](https://github.com/realm/SwiftLint) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install swiftlint xcodegen
scripts/install-hooks.sh
xcodegen generate
open MaintenanceWatcher.xcodeproj
```

Build and start. Without arguments the app reads your token from `gh auth token` and queries GitHub, read-only. With `--mock` it shows a fixed sample list and needs no network:

```sh
xcodebuild -project MaintenanceWatcher.xcodeproj -scheme MaintenanceWatcher \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData build
open -n "build/DerivedData/Build/Products/Debug/Maintenance Watcher.app"
open -n "build/DerivedData/Build/Products/Debug/Maintenance Watcher.app" --args --mock
```

The app has no Dock icon. Look for the package glyph in the menu bar. A left click opens the list, a right click offers Refresh and Quit.

### Checks

```sh
scripts/check.sh              # everything CI runs
scripts/check.sh --core-only  # the core package only; also works on Linux
```

Layout, boundaries and working rules are in [AGENTS.md](AGENTS.md). Decisions are recorded in [docs/adr](docs/adr). When something does not work, see [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

### Releases

Not set up yet. The release process (signing, notarisation, Sparkle updates) is part of milestone M5 and will be documented here.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md), [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) and [SECURITY.md](SECURITY.md).

## Licence

[MIT](LICENSE), copyright Thorsten Rinne.

Built with [Claude Code](https://claude.com/claude-code).
