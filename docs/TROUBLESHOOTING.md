# Troubleshooting

Start with the Diagnostics panel: open the popover, click the gear, scroll to **Diagnostics** and choose **Run Diagnostics**. Each check says pass or fail and one line why. **Copy as Text** copies the result; it contains no token and no pull request text, and it names owners and repositories only when "Include owner and repository names" is switched on and applied with Done.

Each account has its own block in Diagnostics, headed "Account 1", "Account 2" and so on. The number counts the accounts in use, in order, and is the same as `account=N` in the log. Switch on "Include owner and repository names" to see host and login instead.

The app only reads. Nothing here can change a pull request.

## No pull requests show up

| Diagnostics says | What it means | What to do |
| --- | --- | --- |
| GitHub CLI: not found | `gh` is neither at `/opt/homebrew/bin/gh` nor at `/usr/local/bin/gh`. An app started from Finder does not see your shell's `PATH`. | Install it (`brew install gh`), or enter its path in Settings > Accounts, or store an own token. |
| GitHub CLI: found, but not logged in | `gh auth token` gave nothing for this host. | Run `gh auth login` in a terminal (for GitHub Enterprise Server: `gh auth login --hostname <host>`). |
| Token: no token available | Neither the CLI nor the keychain has a token for the host. | One of the two rows above, or save a token in Settings > Accounts. |
| Token: the hosting platform rejected the token | The token is expired, revoked, or not authorised for single sign-on. | Log in again or create a new token. For an organisation with SSO, authorise the token for it. |
| Host: cannot be reached | No answer from the host. | Check the network and the host name in Settings > Accounts. |
| Owners: 0 searched | Every owner is switched off. | Settings > Scope > Load Owners, and switch at least one on. |
| Pull requests: … 0 classified as updates | Pull requests were found, but none is a dependency update by the rules: Dependabot or Renovate author or branch, the agent label or branch prefix, or the label `dependencies`. | Check the agent label and branch prefix in Settings > Agent. Renovate's "Configure Renovate" pull request is left out on purpose. |
| Pull requests: … hidden by the ignore list | The updates are there, but ignored. | Settings > Scope: remove entries from the ignored repositories or packages. |
| Partial errors | GitHub answered for some owners only, typically because an organisation requires single sign-on. | Authorise the token for that organisation. |

Also check the list itself: an active filter hides rows. The header then says "… of … shown"; Clear in the filter bar resets it. Forks and archived repositories are left out unless switched on in Settings > Scope.

## One account fails

The popover shows one line for each failed account: its name, the error and the age of its list ("list from 5 min ago", or "no list yet"). The list of that account stays; the other accounts are fresh. The menu bar glyph shows the error state while any account fails. When the account works again, the line goes. Pull requests that were already known do not notify again; a real change during the outage, such as a new security update or a CI run that failed, notifies as usual.

- A refresh that is cancelled marks every account with "unexpected error" until the next pass. The app restarts a refresh on wake, so this can show after sleep. The next scheduled refresh clears it.
- A refresh asked for while another one runs is ignored. After you edit or add an account, its first list can wait for the next scheduled refresh.
- A new account's first list is recorded without notifications.
- Two accounts on the same host need a login each (Settings > Accounts), so that `gh auth token --user <login>` and the own token tell them apart. A login starts with a letter or a digit and has letters, digits, hyphens and underscores only.
- A token is handed out only for the host it was saved for. After you change an account's host, enter the token again.

## Security updates are not marked

"Security alerts: not readable" means the token may not read Dependabot alerts for every repository. The app then relies on the `security` label. A fine-grained token needs read-only access to Dependabot alerts; the `gh` login has it for repositories you administer.

## The agent's status is missing

An agent pull request shows the badge "Agent" but no summary, no warning and no folded pull requests. Run Diagnostics and read the line "Agent status".

- "0 of 1 agent pull requests carry a status comment": no comment on the pull request fits [the agent convention](AGENT-CONVENTION.md). The usual causes: the comment was written by another account than the one that opened the pull request; it does not start with the marker; the JSON is invalid or has no `result`; the pull request comes from a fork; it is not among the newest 100 comments.
- "the comments of agent pull requests could not be read": the request failed. The next refresh tries again.
- A pull request named in `supersedes` is still a row of its own: it is in another repository, it is not from Dependabot or Renovate, or the agent's result is not `ready`.

## The refresh is slow or less frequent

A refresh takes about ten seconds for 200 open pull requests. "Rate limit: … left" marked as failed, or the note "GitHub's rate limit is low" in the popover, means less than a tenth of the hourly budget is left; the app then waits for the reset, at most three intervals. After a rate-limit answer it sends nothing until the reset time.

## Settings are not saved

The popover shows one of these lines:

- **settings.json cannot be read.** The file is not valid JSON. The app runs on defaults and does not touch the file. Fix it or remove it: `~/Library/Application Support/info.rinne.maintenance-watcher/settings.json`.
- **settings.json was written by a newer version.** An older app is running against a newer file. It uses what it understands and writes nothing.

Before an older file is converted, a copy is kept next to it as `settings.backup-v<N>.json`.

## The token

- The own token is stored in the login keychain, one entry per account, never in `settings.json`. The first account (`primary`) still reads and copies an entry of an earlier version, "Maintenance Watcher token (<host>)"; removing its token or the account deletes that entry too.
- Older versions: a version 1 `settings.json` is converted on start, and `settings.backup-v1.json` keeps the original. An older app cannot read the new file. To go back, install the older app and restore the backup as `settings.json`.
- While the app is not signed with a Developer ID (before v1.0), macOS may ask for the keychain password again after every rebuild, because each build counts as a different app.
- "This token can also write" is a hint, not an error: the app never writes, and a read-only token is sufficient.

## Notifications do not appear

- macOS asks for permission when the first notification is due. Check System Settings > Notifications > Maintenance Watcher.
- The first refresh after installation notifies nothing, by design.
- Each kind can be switched off in Settings > Notifications.
- A pull request that is already red when it first appears does not notify; only a change to failed does.

## Launch at login cannot be switched on

macOS can refuse to register an app that is not in the Applications folder or not signed. The switch then goes back and a line says so.

## Updates

- "Check for Updates…" is greyed out and Settings says "Updates are not set up in this build": the build carries no public update key. This is the case for builds you make yourself before the key is entered in `project.yml`.
- The automatic check can be switched off in Settings > General. Diagnostics shows whether it is on.
- The app verifies the signature of every update before it unpacks it. An update that fails the check is not installed.
- Installed with Homebrew: the cask says that the app updates itself, so `brew upgrade` leaves it alone unless you ask with `--greedy`.

## Files

| What | Where |
| --- | --- |
| Settings | `~/Library/Application Support/info.rinne.maintenance-watcher/settings.json` |
| Notified events | `~/Library/Application Support/info.rinne.maintenance-watcher/notifications.json` |
| Last lists, one per account | `~/Library/Caches/info.rinne.maintenance-watcher/pull-requests.json` |
| Log | `~/Library/Logs/info.rinne.maintenance-watcher/maintenance-watcher.log` (rotated, two older files kept) |

The log holds times, counts and kinds of errors: no token, no pull request title or body, no repository name. Its level is set in Settings > General. Removing the cache or the notifications file is safe; the next refresh rebuilds both, and notifies nothing that time.
