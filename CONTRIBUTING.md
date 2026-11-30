# Contributing

Thank you for helping. This project is at an early stage; please open an issue before starting anything larger, so the work fits the [specification](docs/SPEC.md) and its milestones.

## Set up

You need a Mac with Apple silicon, macOS 26 or later, and Xcode.

```sh
brew install swiftlint xcodegen
scripts/install-hooks.sh
xcodegen generate
```

The core package (`Packages/MaintenanceCore`) also builds on Linux with a Swift 6 toolchain; the app does not.

## Rules that are not negotiable

- The app never writes to a hosting platform. No mutation, no REST call other than GET.
- `MaintenanceCore` imports Foundation only.
- No secrets, tokens, keys or certificates in the repository, in logs or in test fixtures.

The complete list, the layout and all commands are in [AGENTS.md](AGENTS.md).

## Test

```sh
scripts/check.sh
```

All checks must pass. Write tests first for core logic, and use fixtures instead of live calls.

## Commit convention

[Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/), checked by a `commit-msg` hook and in CI:

```
<type>(<optional scope>): <description>
```

Types: `build`, `chore`, `ci`, `docs`, `feat`, `fix`, `perf`, `refactor`, `revert`, `style`, `test`. Keep the subject at 72 characters or fewer and keep commits small.

## Submit

Open a pull request against `main`. Do not edit `CHANGELOG.md`; it is generated from the commit messages, so a clear `feat:` or `fix:` subject is your changelog entry.

 Describe what changed and how you verified it. A decision that changes the specification needs an ADR in `docs/adr`.
