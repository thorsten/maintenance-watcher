# Troubleshooting

Start with the Diagnostics pane of the Settings window: open Settings (the gear in the popover, "Settings…" in the right-click menu, or Command-comma while the app is active), select **Diagnostics** in the sidebar and choose **Run Diagnostics**. Each check says pass or fail and one line why. **Copy as Text** copies the result; it contains no token and no pull request text, and it names owners and repositories only when "Include owner and repository names" is switched on and applied with Save.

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
| Owners: 0 searched | Every owner is switched off. | Settings > Accounts > Scope > Load Owners, and switch at least one on. |
| Pull requests: … 0 classified as updates | Pull requests were found, but none is a dependency update by the rules: Dependabot or Renovate author or branch, the agent label or branch prefix, or the label `dependencies`. | Check the agent label and branch prefix in Settings > Agent. Renovate's "Configure Renovate" pull request is left out on purpose. |
| A pull request on a branch such as `renovate/…` or `dependabot/…` is not listed | It comes from a fork. Anyone can name a branch in a fork, so there the branch proves nothing; the author and the labels still count (ADR 0027). | A bot's own pull requests are found by their author. For a self-hosted Renovate that works from a fork under another account, let it label its pull requests `dependencies`. |
| Pull requests: … hidden by the ignore list | The updates are there, but ignored. | Settings > Refresh > Ignored: remove entries from the ignored repositories or packages. |
| Partial errors | GitHub answered for some owners only, typically because an organisation requires single sign-on. | Authorise the token for that organisation. |

Also check the list itself: an active filter hides rows. The header then says "… of … shown"; Clear in the filter bar resets it. Forks and archived repositories are left out unless switched on in Settings > Accounts > Scope.

## A GitLab account

The app reads GitLab with a personal access token that has the scope `read_api`, over HTTPS on port 443, from GitLab 18.0 on. For a GitLab account Diagnostics shows no GitHub CLI row, and `gh` is never started.

| What you see | What it means | What to do |
| --- | --- | --- |
| "No valid token. Save a token in Settings > Accounts, then refresh." in the popover or in Test Connection | The account has no token in the keychain yet, or GitLab refused it. A new account meets this once: adding it starts a refresh before a token can be saved. | Save a token with the scope `read_api` in Settings > Accounts, then refresh. |
| Token: the hosting platform rejected the token | The token has expired, was revoked, or lacks the scope `read_api`. GitLab answers 401 or 403, and the app reports both as an authentication error. | Create a new personal access token with the scope `read_api` and save it in Settings > Accounts. |
| Host: cannot be reached, and the host is an internal one | The certificate of the instance is not trusted by this Mac. The app never weakens the certificate check. | Put the certificate authority into the system keychain and trust it for SSL. |
| "Enter the host name only …" | The host has a port or a path, for example `gitlab.example.com:8443` or `example.com/gitlab`. Only HTTPS on port 443 without a path prefix is supported. | Use an instance at the root of its host name. The form does not cut the entry for you. |
| `Field '…' doesn't exist on type …` in the last error | The instance is older than GitLab 18.0, so a field the app asks for is missing. Diagnostics shows this text only with "Include owner and repository names" switched on; without it the last error says `unexpected`. The popover's line for the account shows the text either way. | Update the instance to 18.0 or later. |
| A project is missing from the list | The account is no member of it. The app reads member projects only, not projects it can merely see. It also leaves out archived projects and forks unless Settings > Accounts > Scope includes them. | Make the account a member, or add the project under extra repositories with its full path (`group/subgroup/project`). |
| Merge requests of an owner are missing | The owner is the top-level group in the project's path. It may be switched off in Settings > Accounts > Scope. An extra repository is read even then. | Switch the owner on. |
| The list is empty, and Diagnostics says "N open, 0 classified as updates, N skipped" | The instance calls itself by another host name than the one entered (an alias), so every merge request link points to that other host. The app opens links only on the account's host and skips every merge request whose link is elsewhere. | Enter the host the instance uses in its links (the host in a merge request's address in the browser) in Settings > Accounts. |
| Owners: 0 searched, as info | The account is a member of no project, or every owner is switched off. For a GitLab account this is no error. | Make the account a member of the projects, or switch an owner on in Settings > Accounts > Scope. |
| Diagnostics: "GitLab reports no request budget." | GitLab tells no budget in GraphQL, so none is shown. The app slows down only after GitLab answers with 429. | Nothing. This is not an error. |
| Partial errors: "GitLab refused a query as too complex; smaller requests were used." | The instance has a lower complexity limit than expected. The app switched to one project per request. The refresh is slower but complete. Diagnostics shows this text only with "Include owner and repository names" switched on; without it the line says "The platform sent errors together with data." | Nothing, unless the refresh fails with "GitLab refused the query as too complex." Then report it. |
| An account with many projects refreshes slowly | The cost grows with the member projects and their open merge requests. Diagnostics shows the line "Requests: N for M projects" and the number of merge requests. | Switch off owners or move projects out of the account's membership. |
| "Review required" on every merge request nobody has approved, and "none" after one approval by anyone | On Community Edition, and on Enterprise Edition without the approval feature (it belongs to the paid tiers), GitLab's `approved` only says whether anyone has approved. So a merge request without any approval shows "review required", and one approval by a colleague turns it to "none". With the approval feature on Enterprise Edition, "review required" means required approvals are missing. Your own approval always shows "approved". | Nothing. The counter is not affected: a merge request counts until you approve it yourself. |
| A Dependabot merge request is not listed | Dependabot for GitLab is not supported. | Give those merge requests the label `dependencies`. |

## An Azure DevOps account

The app reads Azure DevOps in the cloud (`dev.azure.com`) with a personal access token for one organisation, with the scope "Code (Read)" and nothing else. Add one account for each organisation. For an Azure DevOps account Diagnostics shows no GitHub CLI row, and `gh` is never started. The adapter was built from Microsoft's REST reference and the owner has checked it against his organisation; a row below says so where another organisation may answer differently.

| What you see | What it means | What to do |
| --- | --- | --- |
| "No valid token. Save a token in Settings > Accounts, then refresh." in the popover or in Test Connection | The account has no token in the keychain yet, or Azure DevOps refused it. A new account meets this once: adding it starts a refresh before a token can be saved. | Save a token in Settings > Accounts, then refresh. |
| Token: the hosting platform rejected the token | The token has expired, was revoked, is for another organisation, or lacks the scope "Code (Read)". Azure DevOps may answer a wrong token with a redirect to a sign-in page instead of a 401. The app reports a sign-in page and a 401 as an authentication error and never follows the redirect. A 403 is an authentication error only on the identity and the repository list (and the refresh fails when every project is refused); on one project, one pull request or one check it is a partial error shown in Diagnostics. | Create a personal access token for this one organisation with the scope "Code (Read)" and save it in Settings > Accounts. |
| The token worked and stopped working, or a global token is offered | Microsoft is retiring personal access tokens that are valid for all organisations ("global" tokens). A token for one organisation is not affected. | Create the token for the single organisation, not for "All accessible organizations". |
| "Enter the organisation's name only, for example contoso. An address is not supported." | The field holds an address, such as `https://dev.azure.com/contoso` or `contoso.visualstudio.com`. Only organisations in the cloud under `dev.azure.com` are supported, not Azure DevOps Server. | Enter the name only, for example `contoso`. |
| "Azure DevOps: not found. Check the organization name …" | The organisation does not exist or was renamed. | Correct the organisation in Settings > Accounts. The stored token stays; enter a new one if it is not valid for the new organisation. |
| A project is missing from the list | The token cannot read it, or it has no Git repository, or it is switched off. Diagnostics names a project the token cannot read as a partial error (with "Include owner and repository names" switched on). The app also leaves out disabled repositories and forks unless Settings > Accounts > Scope includes them. | Give the token access, switch the project on, or add the repository under extra repositories as `project/repository`. |
| A pull request is missing, and it is an update only by its label | Microsoft's reference does not promise labels in the pull request list; the owner's organisation sends them. Without them a pull request that is a dependency update by its label alone is not found. One with the branch prefix `renovate/`, the Renovate bot as author or the usual title is found. | Use the branch prefix `renovate/`, or report it. |
| CI shows none for a pull request that has a status check | The type id of the status check policy is not known yet, so status checks do not count. Build validations do. | Nothing yet; the owner's check (c) is to find the id. |
| CI shows none for every pull request, and Diagnostics has a partial error "The checks of … could not be read." | The app reads the checks of each update pull request from the policy evaluations, a preview endpoint (`7.1-preview.1`) that may be refused for the token or changed by Microsoft. Without it CI is none and the review state comes from your vote only. | Check the token scope. If it persists, report it. |
| "Review required" on a pull request you approved as a member of a group | A vote cast through a group is not looked at; only your own vote counts as approved. | Cast the vote as yourself on the platform. |
| A pull request shows no agent status | Only the comments of the pull request's creator count, matched by its identity, and the comments of a pull request from a fork are never read. A status comment by another account changes nothing. | Let the agent write its status comment as the creator of the pull request. |
| Ignore list: an entry does nothing | The entry for Azure DevOps has three parts: `organisation/project/repository`. "Ignore Repository" on a row writes it in that form. A hand-typed entry with two parts matches nothing. | Type all three parts, with the spaces of the names. |
| Diagnostics: the request count is high | Each update pull request costs two requests, and each agent pull request one more. A hundred open update pull requests mean about two hundred requests per refresh. | Switch off projects you do not need. The app stretches its interval when Azure DevOps reports that the budget is nearly used. |
| A Dependabot pull request is not listed | A pull request of a pipeline that runs Dependabot is recognised by its branch: it must start with `dependabot/`. With another branch separator in the Dependabot configuration (`dependabot-…`) no rule matches. | Keep the default separator `/`, or give those pull requests the label `dependencies`. |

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

A refresh takes about ten seconds for 200 open pull requests. "Rate limit: … left, resets in … min" marked as failed, or the note "GitHub's rate limit is low" in the popover, means less than a tenth of the hourly budget is left; the app then waits for the reset, at most three intervals. After a rate-limit answer it sends nothing until the reset time.

## Settings are not saved

A change in the Settings window is applied with **Save**. **Cancel**, Escape and **Discard** in the close question drop it. If Save leaves the window open, the Accounts pane shows the refused account and the reason under the field it is about.

The Settings window shows one of these lines above every pane:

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
