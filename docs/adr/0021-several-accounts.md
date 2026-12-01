# 0021: Several accounts (M7, delivery 1)

- Status: accepted (owner decisions of 1 December 2026 marked as such)
- Changes ADR 0014 (the cache and the error line) and ADR 0015 (settings and credentials), and the specification's "Account" and "Scope" settings.
- Design: [docs/superpowers/specs/2026-12-01-multi-account-design.md](../superpowers/specs/2026-12-01-multi-account-design.md). Where the two differ, this record is the truth.
- M7 is cut into three deliveries: several accounts on GitHub (this record), the GitLab adapter, the Azure DevOps adapter.

## Context

The owner has more than one GitHub account and uses GitHub Enterprise Server next to github.com. He wants one list and one counter for all of them. Until now the app knew one host, one adapter, one token and one cache. A second platform needs several accounts first, so this delivery builds them with the one adapter that exists.

## Decision

**Owner decisions**

- **The core coordinates.** `MaintenanceCore` runs all accounts at the same time, keeps the partial-failure rule and merges the lists. The app only shows the result.
- **Any number of accounts, also on one host.** A private and a work account on github.com are two accounts.
- **One list, one counter, one attention state.** There are no lists or counters per account.
- **A failed account keeps its last list.** The other accounts are fresh. A failure never makes pull requests look closed, so the ledger of ADR 0010 forgets nothing and nothing notifies twice.
- **The same pull request in two accounts is shown once.** The fresher copy wins; on equal times the earlier account wins. It counts as approved when any account approved it.
- **Global, not per account:** ignore list, filters, notification switches, agent rules and refresh interval. **Per account:** platform, host, login, credential source, `gh` path and the fetch scope (excluded owners, extra repositories, include forks, include archived).
- **`--mock` stays one account.**

**Accounts**

- The existing account, and the default account of a fresh installation, have the id `primary`. An account added later gets a lowercase UUID string. The id never changes and keys the keychain entry, the cache and the state.
- Two accounts may not share platform, host and login, compared without case. Settings refuses the duplicate.
- A login must start with a letter or a digit and contain only letters, digits, hyphens and underscores, at most 100 characters. Settings refuses anything else. With a login, the app runs `gh auth token --user <login>`; without one it takes the host's active `gh` account.
- Settings has a list of accounts. Adding and removing apply at once: removing deletes the account's token and its cached list. Field edits stay in the draft until Done. The last account cannot be removed. An invalid host and an invalid login are refused.
- A host is stored trimmed and in lower case: when the settings file is read, when an account is added and when one is edited (review). The host goes into every pull request's id; written in two cases, it listed and notified one pull request twice, and an edit of the case alone changed every id.
- A token typed in Settings and the reason Done refused an edit belong to the selected account. Both are emptied whenever another account is selected, also through adding, removing or a refused Done, and the token after it was saved (review). Before, a token typed for one account could be saved for another.

**Settings file, schema 2**

- `accounts` replaces `account`. The fetch part of `scope` moved into each account. `scope` keeps `ignored_repositories` and `ignored_packages`.
- On start, a version 1 file is migrated after a backup, `settings.backup-v1.json`. Its account becomes `primary`. The old `account` key and the four moved keys are removed from the file on the next save. Unknown keys survive.
- An entry without an id, with a duplicate id or with a duplicate identity is dropped. An entry with an unknown `platform` stays in the file and is not used.

**Keychain**

- One entry per account under `<id>|<platform>|<host, lowercased>`. The parts escape `%` and `|`. A token is found only for the platform and host it was saved for, so it never travels to another host.
- Only the account `primary` on GitHub reads the old per-host entry (review: the single-account versions stored GitHub tokens only), and it copies it to the new entry on the first read. Saving a token for `primary`, removing its token and removing the account delete the old entry too (review). Without that, a replaced token came back after the host was switched away and back.

**Cache, schema 2**

- One list with its own time per account id, as a JSON object keyed by id. A version 1 cache is read as the list of `primary` and is not deleted.
- The cache is written after every pass, a failed one too, and whenever a list is dropped.
- An account's list, and a result fetched while the settings changed, is kept only while the account's identity is unchanged: platform, host and login, compared without case (review; the plan said host only).

**Merge and schedule**

- Merge: fresh before old, earlier account on equal times, approved when any account approved.
- A rate-limited account is skipped until its reset. The interval is stretched only when every asked account is low on budget.
- The first list of an account is recorded without notifications, so a new account does not flood the owner.
- A pull request's link is opened only when its repository's host is the host of a configured account and the link is on that same host (review: before, any configured host was accepted). A link from a notification is opened only on the host of a configured account.

**Popover**

- One line per failed account: "<name>: <error> – list from <time>", or "no list yet".
- A group heading shows the host only when the same owner and name exist on two hosts.
- With no usable account, the wording for a missing sign-in is shown.

**Diagnostics**

- One block per usable account. "Account 1", "Account 2" count the usable accounts in order, the same number as `account=N` in the log. With "include names" off, the Host and Token details no longer print host or login; they did before.

## Consequences

- The real keychain code is not covered by tests, as the project rule says. Only the manual checklist covers it, including the migration of the old entry.
- A pass belongs to the model and is not cancelled with its caller: the scheduler restarts its loop on wake, which cancels the caller only. A refresh asked for during a pass runs once after it, so an account that was edited or added meanwhile is asked too. A wake while a pass is in flight therefore leads to at most one follow-up pass; accounts waiting for a rate-limit reset are skipped in both. A pass that is cancelled anyway changes no account: lists, times and errors, a rate limit included, stay as they were.
- Nothing was run against a second real account. Tests use the mock adapter and fixtures.
- `L10n.swift` carries an inline `swiftlint:disable file_length`, because the text keys grew.
- An old app cannot read a version 2 settings file: it reports a newer version and writes nothing (ADR 0015). A downgrade means restoring `settings.backup-v1.json`.
- GitLab and Azure DevOps need only an adapter and a `Platform` case; the account list, the merge and the cache already hold them.
