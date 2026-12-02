# 0026: The acceptance criterion on request cost says what a refresh costs

- Status: accepted (owner decision, 2 December 2026; the last clause of the new wording is the author's correction, named below)
- Changes the specification's acceptance criterion "A refresh for 50 repositories needs no more than a handful of API requests…" and the first sentence of its section "GitHub adapter". Follows from ADR 0013; no code changes.

## Context

The criterion was written for the first query design: one search per owner that fetched every field, so that the number of requests did not depend on the repositories or the pull requests. ADR 0013 replaced that design with a refresh in two steps, because the first one took 29 seconds on the owner's account. That record already said that the number of requests now grows with the updates and that "a handful" no longer holds for the owner's account. The criterion and the sentence in the section "GitHub adapter" were not changed then.

An audit of the acceptance criteria on 2 December 2026 found that no test counted the requests of a refresh for 50 repositories, and that the criterion as written could not be met by the adapter the owner chose.

What the criterion was for still holds: a refresh sends no request for each repository, and it stays within the rate limit at the shortest interval.

## Decision

The criterion reads:

> A refresh sends no request per repository. On GitHub its requests grow with the owners and the open pull requests: one search page per 100 open pull requests of an owner, one details request per 25 update pull requests, and one alerts request per 25 repositories that have updates. At a 1-minute interval it stays within the rate limit; when the budget runs low, the app stretches the interval instead of failing.

The owner approved this wording with the clause "and the alerts of the repositories that have updates". The measurement then showed that the alerts are read in batches of 25 repositories, so the clause names the batch. That is the author's correction; it makes the sentence say more, not less.

The first sentence of the section "GitHub adapter" is changed to match.

## Evidence

- `RequestCountTests` in `GitHubAdapterTests` counts the requests of a refresh by kind, for one owner:
  - 50 updates in 50 repositories: 1 search page, 2 details requests, 2 alerts requests.
  - The same 50 updates in 5 repositories: 1 search page, 2 details requests, 1 alerts request.
  - 50 updates in 50 repositories and 150 pull requests that are not updates: 2 search pages, 2 details requests, 2 alerts requests.
- The stretched interval: `RefreshPolicyTests` ("a low budget waits for the reset, but no longer than three intervals") and `AccountListModelTests.stretchedOnlyWhenAllLow`.
- A real account: the measurement in ADR 0013 (14 requests for 145 updates in 28 repositories; at a 1-minute interval about 840 of 5,000 points per hour).

## Consequences

- The criterion can be checked by a test, and a change to a batch size fails that test.
- The criterion names GitHub only. GitLab reports no request budget (ADR 0022). Azure DevOps needs about two requests for each update pull request (`docs/AZURE-DEVOPS-REQUESTS.md`); the criterion makes no promise for it.
- Not covered: an account so large that the requests of one refresh use up the budget of an hour. Nothing caps the number of details and alerts requests; a search returns at most 1,000 results per owner. Such an account gets the stretched interval and, after a rate limit answer, the backoff.
- "Stays within the rate limit at a 1-minute interval" rests on the one measured account and on the stretching, not on a test with the real service.
