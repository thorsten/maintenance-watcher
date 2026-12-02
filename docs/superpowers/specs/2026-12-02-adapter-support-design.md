# Shared support code for the three adapters: design

Status: draft, waiting for the owner's approval. Written on 2 December 2026.

## Why

The GitHub, GitLab and Azure DevOps adapters each carry their own copy of the same helper code. ADR 0022 and
ADR 0024 put the extraction off until the GitLab acceptance; the owner accepted GitLab and Azure DevOps on
2 December 2026 and asked for the extraction now. The aim is one copy of what is the same, so that a fix to
the request slots or the backoff is made once.

## Goals, non-goals, anti-goals

- Goal: the code that is the same in two or three adapters exists once.
- Goal: no change in behaviour. Every existing test passes unchanged, apart from tests that move with the code
  they test.
- Non-goal: a shared transport. Each client keeps its own call that sends the request, its own reading of
  status codes and rate limit headers, its own address building and its own authentication.
- Non-goal: any change to the adapters' public interface or to the app.
- Anti-goal: weakening the read-only boundary. Requests still leave the app in exactly the three client files
  and Sparkle; the Azure DevOps target still sets no method and no body.

## Approaches

1. **Share only what does not send (chosen by the owner).** A new target holds the helpers; the sending call
   stays in the three clients and `scripts/check-read-only.sh` keeps its rules. About fifteen lines of sending
   code stay threefold.
2. A shared transport that sends for all three. One sending file, but it must be able to POST for GraphQL and
   GET for Azure DevOps, so "the Azure DevOps target can only read" would depend on its callers, and the
   read-only check would have to be rewritten. Rejected: it trades the project's best-guarded boundary for
   fifteen lines.
3. The helpers in `MaintenanceCore`. No new target, but the core would get code that knows `URLSession`
   (`RedirectRefusal`); the core has no network today. Rejected.

## Design

A new target `AdapterSupport` in `Packages/MaintenanceCore`: Foundation only, depends on `MaintenanceCore`,
builds and passes its tests on Linux, is not a product of the package. The three adapter targets depend on
it. Its declarations have `package` access, so they are visible to the adapters and to nobody else.

It holds:

- `concurrently(_:limit:_:)`: the helper that runs work for every input, a few at a time, and returns the
  results in the order of the inputs. Today the same seventeen lines in all three adapters.
- `RequestGate`, an actor: the request slots (at most N requests at a time, waiters in order) and the block
  after a rate limit answer (`blockedUntil`, the check before a request, `block(until:)` with its
  `AdapterError.rateLimited`), with the default and the longest backoff. Today the same in all three clients.
- `RedirectRefusal`: the session delegate that follows no redirect. Today in the GitLab and the Azure DevOps
  client.
- `GraphQLRequest` and `GraphQLValue`: the body of a GraphQL request. Today the same in the GitHub and the
  GitLab client. `Envelope` and `GraphQLError` stay per adapter, because GitHub's error has a `type`.
- `shortened(_:)`: the first line of a message, cut to length. Today in the GitHub and the GitLab client.

What stays where it is: `public typealias TokenProvider` in each adapter (it is part of each public
initialiser; one line each), the sending call with its mapping of a failed connection, `check(status:)`, the
rate limit headers, the endpoint and address building, authentication.

Rules that hold afterwards:

- `scripts/check-read-only.sh` is unchanged in what it forbids. `AdapterSupport` is not in its list of files
  that may send, so a sending call or an HTTP method there fails the check; `scripts/test-read-only.sh` gets
  one case that proves it.
- `AGENTS.md` (layout table) and the ADR name the new target. A new ADR 0025 records the decision and closes
  the notes in ADR 0022 and ADR 0024.

## Tests

- The tests of the moved code move to a new test target `AdapterSupportTests` (order of results, the limit on
  concurrent work, an error ends the run, cancellation; slots and waiters; the block and its error; the
  redirect refusal). Where an adapter's test covers the same behaviour through the client, it stays.
- `scripts/check.sh` ends with "All checks passed." and the Linux check passes.

## Calls made by the author

- The name `AdapterSupport` and `RequestGate`.
- The gate is its own actor rather than state inside each client actor; a request crosses one more actor
  boundary. If a test of timing breaks on that, the builder may keep the state in the client and share only
  the code as functions.
- `package` access rather than `public` with `@_spi`.
- If a helper turns out to differ in a way this document missed, it stays per adapter and the ADR says so.

## Left to the builder

File names inside the target, the exact signatures, and which existing tests move.
