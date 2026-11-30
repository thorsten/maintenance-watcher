# 0009: Adapters deliver snapshots; the core classifies and parses

- Status: accepted

## Context

The specification puts classification and parsing into the core and platform knowledge into adapters, but does not say in which form an adapter hands over a pull request that is not yet classified.

## Decision

- An adapter fills a `PullRequestSnapshot` per open pull request: the platform's data without interpretation, including author login, head branch, labels, body, commit messages and whether an open security alert links to it. `PullRequestClassifier.classify` turns snapshots into `UpdatePullRequest` values or drops them.
- `PlatformAdapter.listUpdatePullRequests` keeps returning `[UpdatePullRequest]`. An adapter calls the classifier itself, with the rules from the settings.
- **Classification** follows the specification's order. Bot logins match with and without the `[bot]` suffix, because platform APIs report both forms. Labels are compared without regard to case. An empty label or prefix in the settings matches nothing.
- **Parsing order.** Dependabot: metadata block of the commit messages (names, target versions, stated update type), then the version lines and the table in commit messages and body (previous versions), then the title. Renovate: the body table, found by its `Package` and `Change` headers so that a varying column set does not matter, then the title. Agent and unknown origin: both formats are tried, then the title.
- **Update type** is computed from both versions: range operators and a leading `v` are ignored, up to four numeric components are compared, of a compound range the lower bound counts. Hex strings of seven or more characters are digests. ISO dates and eight-digit numbers are not versions. Calendar versions such as `2026.11.20` compare like any dotted number. When the versions decide nothing, the type the bot states is used (Dependabot's `update-type`, Renovate's `Update` column).
- **Ecosystem** comes from Dependabot's branch name and from the datasource in Renovate's diff and badge links. It is `nil` when neither is present.
- **Security** is the `security` label, a linked alert, or `[SECURITY]` in the title of a Renovate pull request.
- Parsing never throws. Whatever cannot be read is shown with its title and `unknown` values.
- Parser fixtures are real pull requests from public repositories, shortened as described in the fixtures' README.

## Consequences

- Dependabot's metadata block lives in commit messages. The GraphQL field list in the specification does not name commit messages; M2 must add them to the query or rely on the body, which the tests show is enough for names and versions.
- Regular expressions are created per call, because `Regex` is not `Sendable`. A refresh parses a few dozen bodies; this is not measurable.
- Renovate is not in use on the owner's repositories. Its detection is covered by fixtures from other public repositories only.
