# 0016: Release pipeline, Sparkle and the project site

- Status: accepted (tap name and key handling: owner decisions, 30 November 2026); the site's languages are changed by [ADR 0017](0017-site-english-only-with-legal-notice.md)
- Resolves the open question "Homebrew tap" of the specification.

## Context

M5 brings signing, notarisation, Sparkle updates, the Homebrew cask and the website. Sparkle's documentation and the help of its tools (version 2.10.1) were read on 30 November 2026 before any of this was written.

## Decision

**Sparkle**

- Sparkle 2 is the only runtime dependency, added through Swift Package Manager in `project.yml` and pinned to an exact version. Dependabot does not read `project.yml`, so the version is raised by hand; the release workflow also pins the checksum of Sparkle's tools.
- `App/Info.plist` holds only Sparkle's keys: `SUFeedURL`, `SUPublicEDKey`, `SUEnableAutomaticChecks` (on, so there is no question on the second launch) and `SUVerifyUpdateBeforeExtraction` (on). Both values come from build settings.
- The owner creates the key pair. Until the public key is in `project.yml`, the updater is not started at all, the menu item is disabled and Settings says so. A key that is not 32 bytes of base64 counts as missing.
- The automatic check is Sparkle's own setting (user defaults). It is not duplicated in `settings.json`, as Sparkle's documentation asks.
- The update archive is the disk image (APFS, lzfse), as Sparkle recommends.

**Release workflow**

- Runs on tags `v*`. Each step is a script in `scripts/release` that also runs locally.
- Signing uses Xcode's archive and Developer ID export, which signs Sparkle's nested helpers; Sparkle's documentation says nothing more is needed then. The certificate lives in a keychain that exists only for the job.
- Notarisation accepts an App Store Connect API key or an Apple ID. The disk image is notarised and stapled; its checksum is taken afterwards.
- The feed is written by Sparkle's `generate_appcast`, which reads the private key from standard input. It holds the latest release, with the changelog section as release notes, and points to the release's download address. It is uploaded as a release asset; the Pages workflow puts the feed of the latest release next to the site. No workflow commits to the repository.
- The build number is the commit count, which only grows on `main`.
- Missing secrets never fail the run: the step is skipped, the summary says so, and anything not signed and notarised is a pre-release that is offered neither as an update nor through Homebrew.
- An unsigned build switches the hardened runtime off, because under an ad hoc signature library validation would keep Sparkle from loading.

**Changelog and release command**

- `scripts/changelog.sh` generates `CHANGELOG.md` from Conventional Commits (features, fixes, performance). `scripts/release.sh <version>` is the release command: version, checks, changelog, commit, tag. It pushes nothing.

**Homebrew**

- The tap is `thorsten/homebrew-tap`; install with `brew install --cask thorsten/tap/maintenance-watcher`. The cask declares `auto_updates true`, Apple silicon and macOS 26, and uses the Sparkle feed for `livecheck`.
- The release workflow writes the cask with a token for the tap only. This is the workflow's write access and does not touch the rule that the app never writes to a hosting platform.

**Site**

- Two static pages, English and German, with one stylesheet and one small script. No framework, no build step beyond copying, no external resource, no cookie, no storage. A content security policy allows only the site's own files.
- The language follows the browser on the first visit: the script sends a German browser to `/de/` unless the visitor came with `?lang=` or from the site itself. Without JavaScript the English page shows, with a visible link to German.
- Screenshots are rendered from the mock list in both appearances and languages.

**Read-only check**

- Completed: besides mutations and HTTP write methods it now fails when a network request is sent outside the GraphQL client, when Sparkle is used outside the updater, or when a process is started outside the `gh` lookup. It runs in CI on every push.

## Consequences

- The signed path (certificate import, export, notarisation, feed, cask) has never run: it needs the owner's secrets. Only the unsigned path was run, locally.
- The app's own network traffic is now GitHub's API plus, through Sparkle, the project site (feed) and GitHub Releases (download).
- Sparkle offers "automatically download and install" in its own update dialog; that is Sparkle's interface and not part of Settings.
- Delta updates are not produced.
