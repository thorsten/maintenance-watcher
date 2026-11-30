# 0004: SwiftLint, toolchain swift-format and a plain commit-msg hook

- Status: accepted

## Context

The specification asks for SwiftLint, swift-format and a `commit-msg` hook written as a shell script.

## Decision

- **swift-format** is the one that ships with the Swift toolchain (`swift format`). No separate install. It owns layout: 4 spaces, 120 columns (`.swift-format`).
- **SwiftLint** comes from Homebrew and checks conventions (`.swiftlint.yml`). Rules that overlap with swift-format's layout are disabled. Two custom rules guard the boundaries: the core imports no UI framework and no adapter.
- **Commit hook**: `scripts/hooks/commit-msg`, a POSIX shell script without dependencies, activated with `git config core.hooksPath scripts/hooks` through `scripts/install-hooks.sh`. CI runs the same script over every commit of a pull request. `scripts/test-commit-msg.sh` tests it.
- **Read-only check**: `scripts/check-read-only.sh` is a first, coarse text search for mutations and non-GET methods in the shipped sources. The specification places the complete check in M5.
- `scripts/check.sh` runs everything that CI runs; CI calls only this script, so local and CI checks cannot drift apart.

## Consequences

- The formatter version follows the installed Xcode. A different Xcode on CI can format differently; if that happens, pin the Xcode version in the workflow.
- SwiftLint is not pinned to a version. A new release with new default rules can turn CI red without a code change.
- Dependabot commits are configured with the prefix `chore(deps)` so they pass the hook. A subject longer than 72 characters would still fail it.
