# Architecture decision records

One record per decision that changes or completes [the specification](../SPEC.md). Records are numbered, short and never rewritten: a later decision gets a new record that supersedes the old one.

Each record has: Status, Context, Decision, Consequences.

| No. | Decision |
| --- | --- |
| [0001](0001-minimum-macos-version.md) | Minimum macOS version is 26 |
| [0002](0002-package-layout-and-test-framework.md) | Package layout, tools version and Swift Testing |
| [0003](0003-xcodegen-for-the-xcode-project.md) | The Xcode project is generated with XcodeGen |
| [0004](0004-lint-format-and-commit-hook.md) | SwiftLint, toolchain swift-format and a plain commit-msg hook |
| [0005](0005-menu-bar-app-shell.md) | MenuBarExtra in window style; app shell choices for M0 (status item superseded by 0014) |
| [0006](0006-m0-counter-and-grouping.md) | M0 ships a minimal counter and grouping |
| [0007](0007-ci-runners-and-pinning.md) | CI runners, pinning and unsigned builds |
| [0008](0008-list-order-and-ignore-list.md) | Order of repository groups, and what the ignore list hides |
| [0009](0009-snapshot-and-parsing.md) | Adapters deliver snapshots; the core classifies and parses |
| [0010](0010-change-detection.md) | Change detection for notifications |
| [0011](0011-github-adapter.md) | GitHub adapter: token, read-only with GraphQL, alerts, errors |
| [0012](0012-renovate-onboarding.md) | Renovate's onboarding pull request is not a dependency update |
| [0013](0013-two-step-refresh.md) | A refresh takes two steps: light search, then details by id |
| [0014](0014-status-item-popover-and-cache.md) | AppKit status item, list interaction, schedule and cache |
| [0015](0015-settings-credentials-notifications.md) | Settings, credentials, notifications, localisation and diagnostics |
| [0016](0016-release-pipeline.md) | Release pipeline, Sparkle and the project site (site languages changed by 0017) |
| [0017](0017-site-english-only-with-legal-notice.md) | The site is English only and has a legal notice (script changed by 0018) |
| [0018](0018-site-version-and-copy-button.md) | The site shows the current version and copies the install command |
| [0019](0019-site-theme-switch.md) | The site has a switch between light and dark, and stores that choice |
| [0020](0020-agent-status-comment.md) | Agent status comment: whose comment counts, folding, warnings (M6) |
| [0021](0021-several-accounts.md) | Several accounts: ids, settings and cache schema 2, keychain, merge, schedule (M7, delivery 1) |
| [0022](0022-gitlab-adapter.md) | GitLab adapter: own target and client, membership discovery, mapping, rule changes (M7, delivery 2) |
| [0023](0023-settings-window.md) | Settings in its own window: sidebar, six panes, draft in the controller, Save and Cancel |
| [0024](0024-azure-devops-adapter.md) | Azure DevOps adapter: own target, REST with GET only, CI from policy evaluations, unconfirmed assumptions (M7, delivery 3) |
| [0025](0025-adapter-support.md) | Shared support code for the adapters: target `AdapterSupport`, what moved and what stayed |
| [0026](0026-request-cost-criterion.md) | The acceptance criterion on request cost: no request per repository, what a refresh on GitHub costs |
| [0027](0027-hostile-input-and-a-stalled-gh.md) | Input the app does not trust: a branch from a fork sets no origin, bounded rate limit waits, no redirects or cookies on GitHub, `gh` with a timeout and one lookup per refresh |
| [0028](0028-refresh-result-and-account-rules.md) | `refresh(in:)` returns list and diagnostics together, requests counted per refresh, `AccountRules` from each adapter, typed internal failures |
| [0029](0029-nothing-is-lost-or-cut-off-silently.md) | The account list is merged entry by entry, a cut-off list says so, unexpected errors as a sentence in both languages, a token changed in place |
