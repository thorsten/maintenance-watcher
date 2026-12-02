# Maintenance Watcher

A read-only macOS menu bar app that shows every open dependency-update pull request across your repositories, and how many of them wait for your review.

| Light | Dark |
| --- | --- |
| ![The popover in light appearance, with sample data](site/assets/popover-light-en.png) | ![The popover in dark appearance, with sample data](site/assets/popover-dark-en.png) |

Project site: <https://thorsten.github.io/maintenance-watcher/>

## What it does

- **One number** in the menu bar: update pull requests that need your review. It disappears when there is nothing to do.
- **One list**: all open update pull requests (and GitLab merge requests, also on self-hosted instances, and Azure DevOps pull requests in the cloud) from Dependabot, Renovate and the maintenance agent, grouped by repository, with package, version change, update type, CI status, age and origin. Filter it, hide repositories or packages, and click a row to open the pull request or merge request on its platform.
- **The agent's verdict**: when your maintenance agent leaves a status comment, the row shows its warning, summary and cost, and bot pull requests it replaced but left open are folded under it. See [the agent convention](docs/AGENT-CONVENTION.md).
- **One notification** when a security update arrives, CI turns red on an update pull request, or the agent has prepared one. Each event notifies once.

English and German, light and dark. The full specification is in [docs/SPEC.md](docs/SPEC.md).

## Read-only and privacy

Maintenance Watcher never writes to a hosting platform: no approving, merging, closing or commenting. Review and merge happen on the hosting platform, in your browser. The adapter contract has no write methods, the app sends read requests and nothing else (GraphQL queries to GitHub and GitLab, GET requests to Azure DevOps), and a check in CI fails when a write call appears in the code.

The app talks to the configured hosting platform, and to GitHub for update checks and downloads, and to nothing else. No telemetry, no account, no server component. Each account has its own token, read from the GitHub CLI or the macOS keychain, and it is never written to a settings file or a log. The cache holds pull request metadata only. Update checks can be switched off.

## Install

Requires macOS 26 or later on Apple silicon.

- **Download:** the disk image from the [latest release](https://github.com/thorsten/maintenance-watcher/releases/latest). Drag the app into Applications.
- **Homebrew:** `brew install --cask thorsten/tap/maintenance-watcher`

The app updates itself and verifies every update's signature before installing it.

> Until the first signed release exists, both ways lead nowhere; build the app yourself as described under Development.

## First start

1. The app has no Dock icon. Look for the package glyph in the menu bar. A left click opens the list, a right click offers Refresh, Settings, Check for Updates… and Quit.
2. Sign in. The app uses the GitHub CLI when it is installed and logged in (`brew install gh`, then `gh auth login`). Otherwise open Settings (the gear, or Command-comma while the popover is open; it opens in its own window) and save a token in the Accounts pane; a fine-grained token needs read-only access to Metadata, Pull requests, Commit statuses, Checks and Dependabot alerts. It is stored in the keychain.
3. For GitLab, also self-hosted, choose GitLab when you add an account in Settings > Accounts, enter the host name only (for example `gitlab.example.com`; no port, no path; HTTPS on port 443) and save a personal access token with the scope `read_api`. The app reads the projects you are a member of, in groups, subgroups and directly. GitLab 18.0 or later is needed. The token is stored in the keychain.
4. For Azure DevOps (cloud, `dev.azure.com`), choose Azure DevOps, enter the organisation's name only (for example `contoso`) and save a personal access token for that organisation with the scope "Code (Read)" and nothing else. Add one account for each organisation. The Azure DevOps adapter was built from Microsoft's REST reference and is not yet checked against a real organisation.
5. To watch more than one account (a second login, or GitHub Enterprise Server next to github.com), add each in Settings > Accounts, and choose Save when you are done. All accounts give one list and one counter. An account that fails keeps its last list and shows its own error line.
6. The first refresh takes about ten seconds for 200 open pull requests. After that the list is there at once on every start, also offline.

If nothing shows up, open Settings > Diagnostics and choose Run Diagnostics. [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) explains each line.

## Development

Needs Xcode, [SwiftLint](https://github.com/realm/SwiftLint) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install swiftlint xcodegen
scripts/install-hooks.sh
xcodegen generate
open MaintenanceWatcher.xcodeproj
```

Build and start. Without arguments the app reads your token and queries GitHub, read-only. With `--mock` it shows a fixed sample list and touches neither network nor your files:

```sh
xcodebuild -project MaintenanceWatcher.xcodeproj -scheme MaintenanceWatcher \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData build
open -n "build/DerivedData/Build/Products/Debug/Maintenance Watcher.app"
open -n "build/DerivedData/Build/Products/Debug/Maintenance Watcher.app" --args --mock
```

The core package (`Packages/MaintenanceCore`) also builds and passes its tests on Linux; the app needs macOS and Xcode.

### Checks

```sh
scripts/check.sh              # everything CI runs
scripts/check.sh --core-only  # the core package only; also works on Linux
```

Layout, boundaries and working rules are in [AGENTS.md](AGENTS.md). Decisions are recorded in [docs/adr](docs/adr).

## Release process

```sh
scripts/release.sh 1.2.3      # version, checks, changelog, commit, tag; pushes nothing
git push origin main && git push origin v1.2.3
```

The tag starts the Release workflow: build, Developer ID signature, notarisation, disk image, Sparkle signature, GitHub release, update feed on the project site, Homebrew cask. [CHANGELOG.md](CHANGELOG.md) is generated from the commit history and never edited by hand. Setup and details: [docs/RELEASING.md](docs/RELEASING.md).

The maintainer creates and stores every secret. Two of them deserve a warning:

> **The Sparkle private key cannot be replaced.** Updates are signed with a key pair that belongs to this app alone; the public half is built into the app. If the private key is lost, existing installs can no longer verify updates and every user has to download a new build by hand. Keep a backup outside GitHub.

When a secret is missing the workflow still runs: it builds unsigned, says so, and publishes a pre-release that is offered neither as an update nor through Homebrew.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md), [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) and [SECURITY.md](SECURITY.md).

## Licence

[MIT](LICENSE), copyright Thorsten Rinne.

Built with [Claude Code](https://claude.com/claude-code).
