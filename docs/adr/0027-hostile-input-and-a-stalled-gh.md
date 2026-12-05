# 0027: Input the app does not trust: fork branches, rate limit headers, redirects, a stalled `gh`

- Status: accepted (owner decision, 5 December 2026; written by a coding agent after a code review on 3 December 2026)
- Changes the specification's "Classification rules" and the sentence on the GitHub CLI in "Auth, security and privacy". Changes ADR 0011 (the token provider) in one point.

## Context

A review of the whole code base found four places where something outside the app could mislead or stop it.

1. **A branch name from a fork set the origin.** The classifier took a head branch that starts with `dependabot/`, `renovate/` or the agent prefix as proof of where a pull request comes from. Anyone can open a pull request from a fork and name its branch freely. Such a pull request was shown with the bot's or the agent's badge and counted, in a list whose point is that its entries can be trusted to be routine.
2. **A rate limit header could stop the app.** The GitHub client passed `Retry-After` and `X-RateLimit-Reset` on unbounded. A value such as `1e30` or `inf` reached `Duration.seconds`, which traps on a number no integer holds. The GitLab client already bounded its header; the Azure DevOps client bounded `Retry-After` but not `X-RateLimit-Reset`.
3. **The GitHub client followed redirects and used the shared cookie store.** The GitLab and Azure DevOps clients refuse both. A redirect would have sent the `Authorization` header's request to another address.
4. **A `gh` that does not answer stalled refreshing for good.** `gh auth token` ran without a timeout and could not be cancelled, and it was started once for every request of a refresh.

## Decision

### A branch counts only in the repository itself

`PullRequestSnapshot` carries `isFromFork`. When it is true, the three branch rules do not apply: the agent prefix, `dependabot/` and `renovate/`, and with it the onboarding branch `renovate/configure`. The author rules, the label rules and the title rule for Renovate's onboarding apply as before: a stranger cannot set the author of a pull request, and only someone with triage rights can label one.

Each adapter says what a fork is:

| Platform | From a fork when | Without the answer |
| --- | --- | --- |
| GitHub | `isCrossRepository` is true | counts as a fork |
| GitLab | `sourceProjectId` differs from `targetProjectId` | counts as a fork |
| Azure DevOps | the pull request has a `forkSource` | counts as the repository itself |

GitHub's details query asks for `isCrossRepository` again, so that step one and the core decide on the same answer (`docs/GITHUB-QUERIES.md`). Azure DevOps is the exception in the last column because the list may leave `forkSource` out (an unconfirmed assumption of ADR 0024): the detail is asked when it could be read, and a pull request whose detail could not be read is judged from the list.

### No wait is longer than an hour

`RequestGate.block(until:)` bounds every reset time: a time that is not finite or not in the future counts as the default backoff of a minute, and no block is longer than an hour. Every adapter blocks through the gate, so the bound holds for all of them, whatever a client passes in. The Azure DevOps client bounds the reset time of its budget the same way, and Diagnostics bounds the minutes it prints.

### The GitHub client refuses redirects and cookies

Like the other two clients: `RedirectRefusal` as the task delegate, and `httpShouldHandleCookies = false`.

### `gh` gets ten seconds, and one lookup serves a refresh

`gh auth token` is terminated after ten seconds, and when the task that waits for it is cancelled. Both count as "not logged in", like any other failure of `gh`.

The app keeps the token `gh` printed in memory for ten seconds (`TokenMemo`), so that the requests of one refresh start `gh` once. Requests at the same time share one lookup. A failed lookup is not kept. A token from the keychain is not kept at all: reading it is cheap, and a token the owner replaced in Settings is used with the next request.

This changes ADR 0011 in one point. The adapter still takes a `TokenProvider` and calls it for every request, and it still stores no token. The app's provider for a GitHub account answers from memory for up to ten seconds.

## Consequences

- A Dependabot or Renovate pull request is found by its author as before. Renovate in fork mode opens its pull requests from a fork: they are found by the author `renovate[bot]`. A self-hosted Renovate that works from a fork under another account is no longer found by its branch alone. The classifier knows a list of such accounts (`ClassificationRules.renovateAccounts`), but the settings have no field for it; until they do, such pull requests need the label `dependencies` and then show with the origin "unknown".
- An agent pull request from a fork is found by its label only. The comments of such a pull request were never read (ADR 0019); that stays.
- On Azure DevOps a pull request from a fork whose list entry carries no `forkSource` and whose detail cannot be read keeps the origin its branch gives it. This needs a 403 on the detail and a fork at once.
- A token `gh` printed lives in the app's memory for up to ten seconds after its last lookup, never on disk and never in a log. After `gh auth logout` or `gh auth switch` the app may use the earlier token for up to ten seconds.
- A `gh` that needs more than ten seconds, for example while it waits for a locked keychain, counts as not logged in for that refresh. The next refresh asks again.

## Evidence

- `OriginClassifierTests` (`originFromFork`, `renovateOnboardingFromFork`), and `ForkTests` in each of the three adapter test targets.
- `RequestGateTests` (`blockIsCapped`, `blockWithoutUsableTime`), `HeaderTests` in `GitHubAdapterTests`, `ClientLimitTests` in `AzureDevOpsAdapterTests`.
- `GitHubCLITests` (`timesOut`, `cancellationEndsProcess`) with a script in place of `gh`, and `TokenMemoTests`.
