# 0013: A refresh takes two steps

- Status: accepted (owner decision, 30 November 2026)
- Supersedes the query design and the speed notes of ADR 0011. Changes the specification's "one search query per owner" and stretches its "handful of API requests".

## Context

With one search per owner that asked for every field, a refresh of the owner's account (three owners, about 200 open pull requests) took 29 seconds. Measurements on 30 November 2026:

- A search page of 50 pull requests with all fields takes three to eight seconds, whichever fields are left out one at a time. A page of 100 ran into GitHub's timeout in one of two tries.
- A search page of 100 with only id, title, author, head branch, labels and the repository's name and flags takes about two seconds.
- `nodes(ids:)` with all fields takes about 2.5 seconds for 25 pull requests, and four such requests in parallel take 3.4 seconds together.
- The pages of one search cannot be fetched in parallel, because each needs the previous page's cursor.

## Decision

1. **Candidates.** One light search per owner, 100 per page, with the fields that classification and the repository filter need. Owners are searched at the same time.
2. **Details.** The core's origin rules run on those fields. Only pull requests that are dependency updates are fetched in full, by id, 25 per request.
3. **Alerts.** The repositories of the updates are known after step one, so their alerts are read at the same time as the details.

At most six requests of a kind run at the same time (since ADR 0020: six in all). A search page that fails on the way is tried once more with half the page size; a details request once more as it is. A pull request that is closed between the steps comes back as null and is left out.

`OriginClassifier` got an entry point that takes author, head branch, labels and title, so that the adapter decides with the core's rules and not with its own.

## Consequences

- Measured on the owner's account: about ten seconds and 14 requests (14 rate-limit points) instead of 29 seconds and ten requests, with the same 145 updates in 28 repositories. At a one-minute interval that is about 840 of 5,000 points per hour.
- The number of requests now grows with the number of updates (one per 25) as well as with owners and repositories. "A handful" holds for an account with few updates, not for this one.
- The largest owner still sets the duration: its search pages come one after the other.
- Pull requests that are not updates are never fetched in full, so their bodies never reach the app.
- Tests cannot rely on the order of details and alerts requests. The stub matches answers to the kind of query.
