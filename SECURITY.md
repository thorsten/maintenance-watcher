# Security Policy

## Supported versions

Only the latest release is supported. The app updates itself; a fix reaches users as a new release.

## Reporting a vulnerability

Please do not open a public issue for a security problem.

Report it privately through GitHub: open the repository's **Security** tab and choose **Report a vulnerability**. This creates a private advisory that only the maintainer can see.

Please include what you found, how to reproduce it and which version or commit is affected. You can expect a first answer within seven days.

## What the app promises

Reports are especially welcome for anything that breaks one of these:

- **Read-only.** The app never writes to a hosting platform. It sends GraphQL queries and nothing else; a check in CI fails when a write call, another network request or another started process appears in the code.
- **Tokens stay put.** A token is read from the GitHub CLI or the macOS keychain for each request. It is never written to a settings file, a log, an error message or the interface.
- **Repository content is untrusted.** Titles, bodies and labels are shown as plain text. Only `https` links on the configured host are opened.
- **Signed updates.** Updates are verified with the app's own EdDSA key before they are unpacked.
- **Nothing leaves the Mac** except requests to the configured hosting platform, the update feed on the project site and downloads from GitHub Releases. There is no telemetry.

## Release secrets

Signing certificates, notarisation credentials, the Sparkle private key and the Homebrew tap token are created and stored by the maintainer as repository secrets. They are never committed, and the release workflow never prints them.
