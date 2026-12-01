# 0020: Agent status comment (M6)

- Status: accepted (owner decisions of 30 November 2026 marked as such)
- Completes the specification's "Level 2: status comment" and "Cockpit behaviour", and changes ADR 0013: a refresh can have a third kind of request, and the limit of six requests holds for all kinds together instead of for each.
- Revised on 1 December 2026 after the review of M6; the changes are marked "(review)".

## Context

Level 2 of the agent convention lets the agent report a result, a summary and the bot pull requests it replaces. The specification gives the comment's format and four lines of behaviour. It leaves open whose comment counts, what happens to a replaced security update, whether a warning notifies, how the comments are fetched, and what exactly "invalid" means.

## Decision

**Owner decisions**

- **Only the author of the pull request.** A status comment counts only when the account that opened the pull request wrote it. The comment can fold open pull requests out of the list and the counter; on a public repository anyone can comment, so a stranger could otherwise hide a security update.
- **A replaced security update marks the agent pull request.** While a folded pull request is a security update, the agent pull request is shown and sorted as one.
- **No new notification.** `needs-attention` and `failed` show a warning on the row and put the menu bar item into its attention state. The three notification kinds of F9 stay as they are.
- **No pull request from a fork (review, owner decision of 1 December 2026).** The author rule alone is not enough: anyone can open a pull request from a fork under a branch named `maintenance/…` and comment on it as its author. The comments of a pull request whose branch is in another repository are never read, so it stays at level 1.
- **Only `ready` folds (review, owner decision of 1 December 2026).** An agent pull request that failed or needs attention folds nothing; the pull requests it names stay rows and count.
- The owner's agent does not write status comments yet. M6 is built and tested against fixtures.

**Core**

- `AgentStatusComment` parses a comment body into `AgentInfo`, which gained `runID`, `supersedes`, `startedAt`, `finishedAt`, `costUSD` and `summary`. `PullRequestSnapshot` gained `comments`; the classifier picks the newest valid status comment of the pull request's author. An invalid newer comment does not hide a valid older one.
- Strictness: the marker must open the comment and the fenced JSON block must follow directly. A wrong type, an unknown schema or an unknown result invalidates the whole comment; an unreadable time or a negative cost only drops that value. Limits: 16 KB of JSON, 500 characters of summary on one line with control characters and line separators removed, 100 replaced numbers, a cost of at most one million dollars (review). The limits are there because the text is untrusted and ends up in the list cache.
- `SupersedeFolding` folds after the ignore list and before the filter. The filter keeps an agent row when it matches the row or one of the pull requests folded under it (review). Only pull requests from Dependabot or Renovate in the same repository are folded; an agent pull request cannot fold another one or one of unknown origin. Two claims on the same pull request: the agent pull request with the lower number gets it.
- `PullRequestOverview.groups`, `counter` and `totalCount` are about rows, so folded pull requests do not count. `unfiltered` keeps every visible pull request: notifications are computed from it, so a new security update notifies whether it is folded or not, and the inherited security mark of the agent pull request cannot cause a second notification. The attention state is computed from the rows before the filter: failed CI of a folded pull request does not raise it, because no row would show why; a folded security update does, through the mark its agent row inherits (review).
- The cache format grows by optional fields. A list cached by an earlier version still decodes.

**GitHub adapter**

- Step one already knows which candidates are agent-prepared. Their comments are fetched with a fifth query, `AgentComments`, by id, 25 pull requests per request, at the same time as details and alerts. Nothing is asked when there is no agent pull request, so the owner's account today pays no extra request. Checked against the live schema; one point per request.
- Only the newest 100 comments of a pull request are read (review; first it was the oldest 100, which loses a status comment on a long-lived pull request).
- Step one reads `isCrossRepository`. A missing answer counts as a fork.
- Details, alerts and comments run at the same time, and together they keep to the limit of six requests in flight: the client holds the limit, not each kind of request (review).
- Reading comments never fails a refresh. When it fails, agent pull requests are shown at level 1 and Diagnostics reports it. Errors that come with the comments are listed in Diagnostics like those of the other requests, and a pull request whose comments are withheld counts as unreadable (review).
- Comments are readable with the permission the app already asks for (pull requests, read). No new token permission.

**App**

- The row shows a warning badge with a symbol and words, never colour alone. Expanding the row shows summary, duration, cost and the folded pull requests; each of those opens in the browser like any other. All of it is rendered with `Text(verbatim:)`.
- The cost is printed as `$0.42` in both languages and is not added up anywhere.
- Diagnostics gained one line: how many agent pull requests carry a status comment, or that the comments could not be read.

## Consequences

- An agent that writes its comment with another account than the one that opened the pull request is not read. That is the price of the first owner decision; the convention says so.
- The standard mock list is unchanged in its counts, so screenshots and the manual checklist stay valid. Its agent pull request now carries a summary, a duration and a cost. Folding is covered by tests and a rendered check, not by `--mock`.
- An agent that works from a fork is not read either.
- The mock list gained a second set, `MockData.agentStates`, for the previews of the warning badges and of the folded pull requests. `--mock` does not show it.
- Not verified against a live agent, because none writes the comment yet.
