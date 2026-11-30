# Fixtures

`PullRequests/*.json` are real pull requests from public repositories, recorded on 30 November 2026 through
the GitHub REST API (read-only). Each file names its `source`.

Recorded as they were: title, author login, head branch, labels and commit messages.

Shortened: in `body`, every `<details>…</details>` block (release notes, changelogs, commit lists) and
Renovate's "Release Notes" section were removed. They hold third-party text that the parsers never read.
The opening lines and the tables are unchanged.

These are inputs for the parsers. The GitHub adapter's recorded API responses (milestone M2) are separate.
