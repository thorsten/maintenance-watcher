# Releasing

A release is a version tag. The tag starts the `Release` workflow, which builds, signs, notarises, packs the disk image, checks the notarised image with Gatekeeper (`spctl`) and the stapled ticket (`stapler validate`), signs the update for Sparkle, publishes the GitHub release, updates the update feed on the project site and the Homebrew cask.

Every secret below is created and stored by the owner. Nothing in this repository, no script and no coding agent creates, prints or stores a key, a certificate or a token.

## One-time setup

### 1. The Sparkle key pair

Maintenance Watcher has its own key pair. Do not reuse the key of another app.

1. Download the Sparkle distribution of the version pinned in `project.yml` from <https://github.com/sparkle-project/Sparkle/releases> and unpack it.
2. Create the pair under an account name of its own, so it cannot be confused with another app's key:
   ```sh
   ./bin/generate_keys --account maintenance-watcher
   ```
   The private key goes into your login keychain; the public key is printed.
3. Enter the **public** key in `project.yml` as `SPARKLE_PUBLIC_ED_KEY` and commit that. Until then the updater is switched off and "Check for Updates…" is greyed out.
4. Export the private key to a file, store its content as the repository secret `SPARKLE_PRIVATE_KEY`, and delete the file:
   ```sh
   ./bin/generate_keys --account maintenance-watcher -x private-key-file
   ```
5. **Keep a backup of the private key outside GitHub**, for example in your password manager. If the private key is lost, existing installs can no longer verify updates: every user would have to download a new build by hand. If it leaks, anyone who can also change the feed could ship an update.

### 2. Apple signing and notarisation

| Secret | Purpose |
| --- | --- |
| `APPLE_CERTIFICATE` | Developer ID Application certificate with its private key, exported as `.p12` and base64-encoded |
| `APPLE_CERTIFICATE_PASSWORD` | Password of that `.p12` |
| `APPLE_SIGNING_IDENTITY` | Name of the identity, for example `Developer ID Application: Your Name (TEAMID)` |
| `APPLE_TEAM_ID` | Your team id |
| `APPLE_ID`, `APPLE_PASSWORD` | Notarisation with your Apple ID and an app-specific password, or |
| `APPLE_API_KEY`, `APPLE_API_ISSUER`, `APPLE_API_PRIVATE_KEY` | notarisation with an App Store Connect API key: key id, issuer id, and the content of the `.p8` file |

### 3. GitHub Pages

Repository Settings > Pages > Build and deployment > Source: **GitHub Actions**. The site appears at <https://thorsten.github.io/maintenance-watcher/>, the update feed at `…/appcast.xml`.

The `github-pages` environment accepts deployments from `main` only. Leave it that way: after a release the Release workflow starts the Pages workflow on `main`, which takes the feed from the new release.

### 4. The Homebrew tap

Create the repository `thorsten/homebrew-tap`. Create a fine-grained token with **Contents: read and write on that repository only** and store it as the secret `HOMEBREW_TAP_TOKEN`. This is the release workflow's write access; the app itself never writes to a hosting platform.

### 5. The `release` environment

Both jobs of the Release workflow that use a secret run in the environment `release`. Set it up once, so that a pushed tag cannot publish anything before you looked at it:

1. Repository Settings > Environments > New environment, name `release`.
2. Required reviewers: yourself. A run then waits for your approval before a step of the job starts.
3. Deployment branches and tags: selected tags only, pattern `v*`.
4. Move the secrets of sections 1, 2 and 4 from the repository secrets into this environment. A workflow on another branch or tag pattern cannot read them then.

Until the environment exists with these settings, GitHub creates it empty on the first run and the workflow runs without waiting, as it did before.

The workflow also refuses a tag whose commit is not on `main`, and it installs SwiftLint and XcodeGen in the fixed versions of `scripts/install-ci-tools.sh`, checked against their checksums.

## What happens when a secret is missing

| Missing | Result |
| --- | --- |
| Signing certificate | The app is built unsigned and the release is published as a **pre-release** with a warning. No update feed, no cask. |
| Notarisation credentials | Signed but not notarised: pre-release with a warning. No cask. |
| `SPARKLE_PRIVATE_KEY` | The release is published, but the update feed is not changed: installed apps are not offered the update. |
| `HOMEBREW_TAP_TOKEN` | The cask is not updated. |

The run summary lists what was done.

## Before each release

1. Run the manual checklist ([MANUAL-CHECKLIST.md](MANUAL-CHECKLIST.md)) against your real account and record the run in its table.
2. Before the first public release only: repeat the name check on the App Store, GitHub and Homebrew. Last result, 30 November 2026: no app, cask or formula of this name; three unrelated GitHub repositories contain "maintenance-watcher" in their name, each without stars.

## The release command

```sh
scripts/release.sh 1.2.3
```

It refuses to run unless you are on a clean `main`. It sets the version in `project.yml`, runs every check, regenerates `CHANGELOG.md` from the commit history, commits both as `chore(release): v1.2.3` and creates the tag. It pushes nothing. To publish:

```sh
git push origin main
git push origin v1.2.3
```

`CHANGELOG.md` is generated and never edited by hand. It lists features, fixes and performance changes; the section of the version becomes the text of the GitHub release and the release notes that Sparkle shows.

## After the release

- The release page shows the disk image and, when the update was signed, `appcast.xml`.
- <https://thorsten.github.io/maintenance-watcher/appcast.xml> names the new version.
- An installed older version offers the update through "Check for Updates…". Sparkle verifies the signature before it unpacks anything.
- `brew install --cask thorsten/tap/maintenance-watcher` installs the new version.

## Building the release steps by hand

The workflow only calls scripts, so each step can be tried locally:

```sh
scripts/release/build-app.sh 1.2.3 123 dist          # unsigned without SIGNING_IDENTITY and TEAM_ID
scripts/release/package-dmg.sh "dist/Maintenance Watcher.app" dist/MaintenanceWatcher-1.2.3.dmg
scripts/release/render-cask.sh 1.2.3 "$(shasum -a 256 dist/MaintenanceWatcher-1.2.3.dmg | cut -d' ' -f1)"
```
