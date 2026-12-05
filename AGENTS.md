# AGENTS.md

The single source of guidance for coding agents and human contributors. A change that alters a command, a boundary or the layout updates this file in the same commit.

## Purpose

Maintenance Watcher is a read-only macOS menu bar app that shows every open dependency-update pull request across the owner's repositories and how many of them wait for review. Every action is a link to the hosting platform; review and merge happen there. The full specification is [docs/SPEC.md](docs/SPEC.md); its "Decisions" section is fixed.

## Hard boundaries

- **The app never writes to a hosting platform.** No GraphQL mutation and no REST write may appear in the code base. The GitHub and GitLab adapters read with GraphQL over POST; that method is set in exactly one place per GraphQL adapter target, its GraphQL client, which sends only the query documents in that target's `Queries.swift`. `PlatformAdapter` has no write methods and must not get any. `scripts/check-read-only.sh` and the adapter's `ReadOnlyTests` check this.
- **The Azure DevOps adapter reads with GET only.** Its REST client sets no HTTP method and sends no body, so it can only send a GET. Its `Endpoint` has no method and no body, and `httpMethod`, `httpBody`, `"POST"` and upload calls do not occur anywhere in its target. `scripts/check-read-only.sh` checks this, `scripts/test-read-only.sh` tests the check, and the adapter's `ReadOnlyTests` check that every request of a refresh is a GET without a body.
- **Requests leave the app through the one client of each adapter target, and Sparkle for update checks:** the GitHub and GitLab GraphQL clients (`GraphQLClient.swift`) and the Azure DevOps REST client (`RESTClient.swift`). The app starts no process other than `gh auth token`. The read-only check enforces both. `AdapterSupport` sends nothing and is not on that list: a sending call, an HTTP method or a request body (`httpBody`) there fails the check. `httpBody` may occur only in the two GraphQL clients, anywhere in `App/Sources` and the package sources.
- **Platform knowledge lives only in adapters.** The core and the UI use the domain model and nothing else. What the app needs to know to set up an account (a fixed host, what a login is, the form of a repository path, what the platform reports) it asks the adapter's `accountRules` through `AdapterFactory`; it keeps no copy.
- **`MaintenanceCore` imports neither AppKit nor SwiftUI.** Foundation only. It must build and pass `swift test` on Linux.
- **Tokens never reach logs, error messages, settings files or the UI.**
- **Repository content is untrusted input.** Pull request titles, bodies, labels and comments are shown as plain text, never as HTML or Markdown.
- **Never create, print, log or commit a key, certificate or token.** The owner creates and stores every secret.

## Layout

| Path | What belongs there |
| --- | --- |
| `Packages/MaintenanceCore/Sources/MaintenanceCore` | Domain model, `PlatformAdapter` protocol, `AccountRules` (what an adapter says about setting up an account) and `HostName`, classification, parsing, sorting, counter, change detection, mock adapter. Foundation only. |
| `Packages/MaintenanceCore/Sources/AdapterSupport` | Helpers the three adapters share (ADR 0025): `concurrently`, the request slots and rate limit block (`RequestGate`), the request count of one refresh (`RequestTally`), `RedirectRefusal`, the GraphQL request body, `ServerMessage.shortened`. Foundation only, `package` access, not a product. It sends no request and has no platform knowledge; the sending call stays in each adapter's client. |
| `Packages/MaintenanceCore/Sources/GitHubAdapter` | The GitHub adapter: GraphQL queries (recorded in `docs/GITHUB-QUERIES.md`), mapping, error handling. |
| `Packages/MaintenanceCore/Sources/GitLabAdapter` | The GitLab adapter, with its own GraphQL client: queries (recorded in `docs/GITLAB-QUERIES.md`), mapping, error handling. All GitLab knowledge lives here. |
| `Packages/MaintenanceCore/Sources/AzureDevOpsAdapter` | The Azure DevOps adapter, with its own read-only REST client (GET only): endpoints (recorded in `docs/AZURE-DEVOPS-REQUESTS.md`), mapping, error handling. All Azure DevOps knowledge lives here. |
| `Packages/MaintenanceCore/Tests` | Unit tests and fixtures: recorded pull requests in `MaintenanceCoreTests/Fixtures`, later recorded API responses. |
| `App/Resources` | Asset catalogue (app icon, menu bar glyphs) and the texts in `en.lproj` and `de.lproj`. |
| `App/Sources` | The app target: status item, popover, the settings window (`SettingsWindowController`, with the draft in the controller and the panes in `Views/Settings`), view model, controller, scheduler, per-account cache, `gh` lookup. `Settings` holds `settings.json` and its accounts, `Services` the keychain (one entry per account), notifications, login item, log and diagnostics (one block per account), `Localization` the text keys. No business logic. |
| `AppTests` | View model tests, driven by the mock adapter. |
| `project.yml` | Source of the Xcode project. `MaintenanceWatcher.xcodeproj` is generated and not committed. |
| `scripts` | Checks, git hooks, the changelog generator, the release command, and the release steps in `scripts/release`. `install-ci-tools.sh` installs SwiftLint and XcodeGen for the workflows in fixed versions with checked checksums. `azure-devops-owner-checks.sh` is not part of any check: the owner sources it in his own terminal to run the five checks against his organisation. |
| `docs` | Specification, agent convention, recorded queries and requests (`GITHUB-QUERIES.md`, `GITLAB-QUERIES.md`, `AZURE-DEVOPS-REQUESTS.md`), troubleshooting, manual checklist, architecture decision records in `docs/adr`. |
| `media` | Icon and glyph drawings as SVG, the source of the images in `App/Resources`. |
| `site` | The project site: one static English page and the legal notice. Two small scripts: `copy.js` copies the install command, `theme.js` switches between light and dark and keeps that choice in local storage (named in the legal notice). The pages work without them. `@VERSION@` and the update feed are filled in at deploy time from the latest release by `scripts/build-site.sh`. |

## Build environment

The app builds only on macOS with Xcode. An agent in a Linux container can build and test the `MaintenanceCore` package only. It must say so in its report and never claim that the app or its UI was verified.

- Minimum macOS version: 26. Apple silicon only.
- Swift 6 language mode with strict concurrency. Warnings are errors in the app build.

## Commands

Install once (macOS):

```sh
brew install swiftlint xcodegen   # swift-format ships with Xcode as `swift format`
scripts/install-hooks.sh          # activates the commit-msg hook
xcodegen generate                 # creates MaintenanceWatcher.xcodeproj; repeat after changing project.yml or adding files
```

Run:

```sh
# Build
xcodebuild -project MaintenanceWatcher.xcodeproj -scheme MaintenanceWatcher \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData build

# Mock mode: fixed sample list, no network
open -n "build/DerivedData/Build/Products/Debug/Maintenance Watcher.app" --args --mock

# Live mode: reads the token from `gh auth token` and queries GitHub (read-only)
open -n "build/DerivedData/Build/Products/Debug/Maintenance Watcher.app"
```

In Xcode, the `--mock` argument is set under Product > Scheme > Edit Scheme > Run > Arguments.

Checks (the same that CI runs):

```sh
scripts/check.sh              # everything: hook test, read-only check, swift test (a warning in the package fails it), swift-format, SwiftLint, xcodebuild test
scripts/check.sh --core-only  # without Xcode, for example on Linux: hook test, read-only check, swift test

swift test --package-path Packages/MaintenanceCore   # core and adapter tests only
swift format format --in-place --recursive App AppTests Packages   # apply formatting
```

## Working rules

- Test-first for core logic. Table-driven tests with real-world inputs.
- Fixtures instead of live calls in tests. No test touches the network or reads a real token.
- Verify every GraphQL field against the live schema before use, and keep `docs/GITHUB-QUERIES.md` and `docs/GITLAB-QUERIES.md` in step with the `Queries.swift` of their adapter. A GitLab field must also exist in GitLab 18.0 Community Edition: look it up in GitLab's source at tag `v18.0.0-ee`, outside `ee/`. For Azure DevOps, check every endpoint, parameter and field against Microsoft's REST reference, version 7.1, before use, and keep `docs/AZURE-DEVOPS-REQUESTS.md` in step with `Endpoints.swift`; what the reference does not show stays marked unconfirmed until the owner's checks answer it.
- One milestone at a time, in the order of the specification. Do not start a milestone before the previous one passes its checks.
- An ADR in `docs/adr` for every decision that changes or completes the specification.
- Dependencies come through Swift Package Manager only and are pinned. Sparkle is the only expected runtime dependency; another one needs an ADR.
- Every UI state has a SwiftUI preview backed by the mock adapter. Views contain no logic.
- Every text the app shows has a key in `L10n` and a wording in English and German. No literal user-facing text in views.
- The log records `LogEvent` cases only. Never add a way to log free text.
- No test touches the real keychain, login items, notification centre, settings file or `gh`.
- Report plainly what was verified and how, and what was not.

## Commits and releases

- Conventional Commits, checked by `scripts/hooks/commit-msg` locally and in CI. Small commits. Types: build, chore, ci, docs, feat, fix, perf, refactor, revert, style, test.
- No `Co-Authored-By` trailer for coding agents.
- The release command is `scripts/release.sh <version>`: it sets the version, runs every check, regenerates the changelog, commits and tags. It pushes nothing; pushing the tag starts the Release workflow. Details: [docs/RELEASING.md](docs/RELEASING.md).
- `CHANGELOG.md` is generated by `scripts/changelog.sh` from the commit history and is never edited by hand.
- A coding agent never pushes a version tag on its own: a tag publishes a release.
- Secrets (signing certificate, notarisation credentials, Sparkle private key, tap token) belong to the owner. Never create, print, log or commit one. The Sparkle public key in `project.yml` is entered by the owner.
- Sparkle is the only runtime dependency, pinned in `project.yml`. Before changing how it is wired, read its current documentation; do not write from memory.

## When unsure

Ask the owner instead of guessing, especially on the open questions at the end of [docs/SPEC.md](docs/SPEC.md).
