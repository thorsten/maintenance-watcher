# 0007: CI runners, pinning and unsigned builds

- Status: accepted

## Context

The specification asks for GitHub Actions on a macOS runner, actions pinned to commit SHAs, and Dependabot for actions and Swift packages.

## Decision

- One workflow, `CI`, on pushes to `main` and on pull requests, with read-only permissions (`contents: read`) and without persisted checkout credentials.
- Job `macos` on `macos-26` (Apple silicon): installs SwiftLint and XcodeGen with Homebrew and runs `scripts/check.sh`.
- Job `linux` on `ubuntu-24.04`, using the Swift toolchain of the runner image: runs `scripts/check.sh --core-only`. This keeps the promise that the core builds on Linux.
- Job `commits` on pull requests: runs the commit-msg hook over every commit.
- Runner images are named by version, not `-latest`. Actions are pinned to full commit SHAs with the version as a comment; the SHA was looked up from the GitHub API when the workflow was written.
- CI builds are signed ad hoc. No secret is used anywhere in this workflow.

## Consequences

- The `macos-26` image ships Xcode 26, while local development may use Xcode 27. The deployment target (macOS 26) keeps both valid, but compiler warnings and formatter output can differ between them.
- The Swift version on both runners follows the runner image and is not pinned.
- Homebrew tools on the runner are not pinned (see ADR 0004).
