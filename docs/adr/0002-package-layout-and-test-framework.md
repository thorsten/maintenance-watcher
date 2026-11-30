# 0002: Package layout, tools version and Swift Testing

- Status: accepted

## Context

The specification fixes one Swift package, `Packages/MaintenanceCore`, with the targets `MaintenanceCore` and `GitHubAdapter`. `MaintenanceCore` must pass `swift test` on Linux. It leaves the tools version and the test framework open.

## Decision

- `swift-tools-version: 6.0` with `swiftLanguageModes: [.v6]`. This is the lowest version that gives Swift 6 language mode, so older Swift 6 toolchains on CI runners and in Linux containers still work.
- Both targets are library products. The app links both; `GitHubAdapter` depends on `MaintenanceCore`, never the other way round. A SwiftLint rule rejects UI framework imports and adapter imports in the core.
- Tests use Swift Testing (`import Testing`), which ships with the toolchain on macOS and Linux. No XCTest, no third-party test dependency.
- The mock adapter lives in the `MaintenanceCore` target, not in a test target, because the app (`--mock`) and the previews need it at run time.
- `AdapterError` and `Scope` live in the core, because the protocol uses them. `Scope` is minimal in M0 (owners and extra repositories); M2 extends it when the GitHub adapter needs more.
- The `GitHubAdapter` target is a placeholder in M0: it performs no request and reports "not implemented". It throws instead of returning an empty list, so the UI never shows "nothing to do" for a missing implementation (F11).

## Consequences

- An agent in a Linux container can build and test the whole package today. If networking differences cost time in M2, the adapter target may become macOS-only, as the specification allows.
- The mock data ships inside the app binary. It contains only invented repositories.
