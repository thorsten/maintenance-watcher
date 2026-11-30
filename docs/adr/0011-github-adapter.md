# 0011: GitHub adapter

- Status: accepted; the query design and the speed notes are superseded by [ADR 0013](0013-two-step-refresh.md)

## Context

M2 implements the GitHub adapter. The specification fixes the search-per-owner design, the error cases and the read-only rule, and leaves the following open.

## Decision

- **Token.** The adapter takes a `TokenProvider` closure and calls it for every request. It stores no token. The app passes a provider that runs `gh auth token --hostname <host>`; `gh` is looked up at the Homebrew locations (`/opt/homebrew/bin`, `/usr/local/bin`) and at an optional custom path. Every failure of the provider is `AdapterError.auth`. The keychain source for an own token is M4.
- **Read-only with GraphQL.** GraphQL reads use HTTP POST, so "no method other than GET" cannot hold literally. The rule is now: POST appears in exactly one place, the GraphQL client; the client sends only the documents in `Queries.swift`; tests prove that each of them is a single query and that a full refresh sends nothing else. `scripts/check-read-only.sh` enforces the first part, `ReadOnlyTests` the rest. The specification's read-only wording is completed by this record.
- **Queries** are recorded in `docs/GITHUB-QUERIES.md`; a test compares that file with the code.
- **Commit messages.** The query also reads the messages of the first five commits, which the specification's field list does not name. Dependabot's metadata block lives there (ADR 0009).
- **Review state.** The owner's own latest review decides (approved, changes requested). Without one, GitHub's review decision only tells whether a review is required. Another reviewer's approval does not count as the owner's, in line with the counter rule.
- **Forks and archived repositories** are filtered on the client from `isFork` and `isArchived`; `archived:false` is also part of the search string. `Scope` gained `excludedOwners`, `includeForks` and `includeArchived`.
- **Security alerts** are read with GraphQL (`vulnerabilityAlerts` with `dependabotUpdate.pullRequest`), in one request per 25 repositories, and only for repositories that have an update pull request. This keeps a refresh at a handful of requests. Reading alerts never fails a refresh.
- **Rate limits.** Every query asks for `rateLimit`; the adapter reports it through `RateLimitReporting`. After a rate-limit answer the adapter sends nothing until the reset time and answers every call with `.rateLimited(resetAt:)`. The reset time comes from `Retry-After`, then `X-RateLimit-Reset`, then the last known reset, else one minute.
- **Errors.** 401 and other 403: auth. 403 or 429 with rate-limit signs: rate limited. Transport errors and 502 to 504: network. Everything else: unexpected, with a fixed text or the first line of GitHub's message. The underlying error is never passed on.
- **Partial failures.** Errors that arrive together with data (for example an organisation that requires single sign-on) do not fail the refresh; they are kept for Diagnostics. One malformed pull request is skipped, not the page.
- **Speed.** A search page of 50 pull requests takes GitHub three to eight seconds, whatever fields are asked for; a page of 100 ran into GitHub's timeout in one of two tries. Pages therefore hold 50, up to four owners are searched at the same time, and a page that fails on the way is tried once more with half the size.
- **Hosts.** Pull requests whose URL is not `https` on the configured host are dropped. Owner and repository names from the settings are checked against GitHub's alphabet before they become part of a search string; repository names for the alerts query travel as variables.
- **Linux.** The adapter target builds and its tests pass on Linux as well.
- **Tests as a host.** When the app only hosts its unit tests it does not refresh at launch, so tests never read the real token or touch the network.

## Consequences

- A refresh of the owner's account (three owners, 204 open pull requests, 145 of them updates in 28 repositories) took 29 seconds and ten requests on 30 November 2026. The pages of one owner cannot be fetched in parallel, so the owner with the most open pull requests sets the duration. This is too slow for a one-minute interval to feel instant; M3 must show the refreshing state, and a faster path (for example fewer fields in the search and a second query for details) is open.

- GitHub's search returns at most 1,000 results per search string. An owner with more open pull requests than that is cut off; the adapter does not detect this yet.
- An account in more than 100 organisations has only the first 100 searched.
- Whether a fine-grained token without the Dependabot alerts permission gets `null`, an error or an empty list is not verified; all three are handled, but the empty list cannot be told apart from "no alerts". Diagnostics (M4) can therefore not always report the missing permission.
- Stretching the refresh interval on a low budget and showing the note are the scheduler's job (M3); the adapter only reports the numbers.
- The token-scope hint (F: "a read-only token is sufficient") needs the `X-OAuth-Scopes` header, which the adapter already records for Diagnostics.
