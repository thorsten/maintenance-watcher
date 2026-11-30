# 0001: Minimum macOS version is 26

- Status: accepted (owner decision, 30 November 2026)
- Resolves the open question "Minimum macOS version" in the specification.

## Context

The specification left the minimum macOS version open, because it decides which SwiftUI and Observation APIs are available. The current release is macOS 27.

## Decision

The app supports macOS 26 and later, on Apple silicon only. The deployment target is `26.0` in `project.yml` and in `Package.swift`.

## Consequences

- The Observation framework (`@Observable`) and `MenuBarExtra` are available without fallbacks.
- APIs introduced in macOS 27 need an availability check or must be avoided.
- CI can build on the `macos-26` runner image.
