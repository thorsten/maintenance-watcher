# 0025: Shared support code for the adapters

- Status: accepted (owner decisions of 2 December 2026 marked as such; the calls the author made are named as calls)
- Closes the notes about the repeated client code in ADR 0022 and ADR 0024. Changes the layout in `AGENTS.md` and the cases of `scripts/test-read-only.sh`; the rules of `scripts/check-read-only.sh` are not changed.
- Design: [docs/superpowers/specs/2026-12-02-adapter-support-design.md](../superpowers/specs/2026-12-02-adapter-support-design.md). Where the two differ, this record is the truth.

## Context

The GitHub, GitLab and Azure DevOps adapters each carried their own copy of the same helper code: the `concurrently` helper, the request slots and the block after a rate limit answer, the body of a GraphQL request, the shortening of a server message, and (in two of them) the session delegate that follows no redirect. The copies were identical apart from comments. ADR 0022 put the extraction off until the third adapter showed its shape. ADR 0024 built the third client and put it off again, to a change of its own after the GitLab acceptance.

On 2 December 2026 the owner accepted the GitLab adapter (on an Enterprise Edition instance) and the Azure DevOps adapter (his checklist, run with v0.8.0), and then asked for the extraction.

## Decision

**Owner decisions**

- **Approach 1: share only what does not send.** A new target holds the helpers. The sending call stays in the three clients.
  - Not approach 2, one shared transport that sends for all three: it would have to POST for GraphQL and GET for Azure DevOps, so "the Azure DevOps target can only read" would depend on its callers, and the read-only check would have to be rewritten. That trades the best-guarded boundary of the project for about fifteen lines.
  - Not approach 3, the helpers in `MaintenanceCore`: the core has no network today, and `RedirectRefusal` knows `URLSession`.
- The design and the plan were approved by the owner.

**The target**

- `AdapterSupport` is a target of `Packages/MaintenanceCore`, not a product. It depends on `MaintenanceCore`, imports Foundation only (`FoundationNetworking` behind `#if canImport`), knows no platform, and builds and passes its tests on Linux. Its declarations have `package` access, so the three adapters see them and nothing else does. The tests are in the test target `AdapterSupportTests`.
- It sends no request. It has no `.data(for:`, `.bytes(for:`, `dataTask(`, upload or download call, no `httpMethod` and no `httpBody`.

**What moved**

- `concurrently(_:limit:_:)`: results in the order of the inputs, at most `limit` at once, the first error ends the run. A limit below 1 counts as 1, so a limit of 0 cannot loop forever or trap in `stride`.
- `RedirectRefusal`: the session delegate that follows no redirect (the GitLab and the Azure DevOps client use it; the GitHub client never had one).
- `GraphQLRequest` and `GraphQLValue`: the body of a GraphQL request (GitHub and GitLab).
- `ServerMessage.shortened(_:)`: the first line of a server message, cut to 200 characters.
- `RequestGate`, an actor: the request slots (waiters get a slot in the order they asked, a slot is freed on every path), the block after a rate limit answer with its `AdapterError.rateLimited`, `defaultBackoff` (60 seconds) and `longestBackoff` (3600 seconds). It has a read-only `queuedCount` that its tests use.

**What stayed in each adapter, and why**

| Stayed | Why |
| --- | --- |
| `public typealias TokenProvider` | It is part of each public initialiser; one line each. The adapters' public interface does not change. |
| `Envelope` and `GraphQLError` | GitHub's error has a `type`, GitLab's has not. Sharing would mean the lowest common shape or an option. |
| The sending call, with the mapping of a failed connection | This is where requests leave the app; the read-only check names these three files. |
| Reading the status, the rate limit headers (`latestRateLimit` and `noteRateLimit` in the Azure DevOps client), the address building and the authentication | They differ by platform. |

**Rules that hold**

- `scripts/check-read-only.sh` forbids what it forbade before. `AdapterSupport` is not in its list of files that may send, so a sending call or an HTTP method there fails the check. `scripts/test-read-only.sh` has two cases that prove it (a sending call and a method in a file of `AdapterSupport`).
- Inside `Sources/AzureDevOpsAdapter` the strings `httpMethod`, `httpBody`, `"POST"`, `"PUT"`, `"PATCH"` and `"DELETE"` still do not occur.
- Requests leave the app in the same four places as before: the two GraphQL clients, the Azure DevOps REST client and Sparkle.

**Calls made by the author**

- The names `AdapterSupport` and `RequestGate`.
- The gate is an actor of its own, not state inside each client actor. A request crosses one more actor boundary.
- `package` access rather than `public` with `@_spi`.
- If a helper differed in a way the design missed, it would stay per adapter. None did; the copies were identical apart from comments.

**What the build changed against the design**

- `RequestGate` has a read-only `queuedCount`, which the tests of the gate use to know that a waiter is queued.
- The clients' `check` became `async`, and in the GitHub client also `decode` and `failure`, because the block is stored in another actor and is read and set with `await`.
- The clamp in `concurrently` (a limit below 1 counts as 1) is new, not moved. No caller reaches it, because each adapter's limits already clamp.
- In the Azure DevOps client the JSON of an answer is now decoded off the client actor, inside the slot. The decoder is a constant and safe to share.
- `scripts/test-read-only.sh` copies `App/Sources` explicitly and has two new cases for `AdapterSupport`.
- The design names a cancellation test for `concurrently`. There is none: the function has no cancellation code of its own, and cancellation is tested where it has one, in `RequestGate`.

## Consequences

- **About fifteen lines of sending code stay threefold**, one in each client. A fix to the way a request is sent is still made three times. This is the price of keeping the read-only boundary in the three named files.
- **A request crosses one more actor.** The gate is its own actor, so the checks and the slot cost a few hops more than state inside the client did.
- **The window between a rate limit answer and the stored block is a few executor hops wider than before.** The race is of the same kind as before: requests that have already passed the check are sent anyway. The worst case is one more request that the server refuses.
- **`work` in `RequestGate.withSlot` runs off the gate actor.** That follows from the language settings today (Swift 6 mode, `NonisolatedNonsendingByDefault` off), so the gate is free while a request is in flight. With the setting on, the synchronous parts of `work` would run on the gate; the limit would still hold, because an actor takes other work while one call waits. If that setting is ever switched on, `withSlot` has to be read again; the doc comment of the method says so.
- **A gap in the read-only check is known.** `scripts/check-read-only.sh` searches `httpBody` only in the Azure DevOps target. A body set in `AdapterSupport` would be caught by review, not by the check. A sending call or `httpMethod` there is caught. *The gap was closed afterwards (2 December 2026): the check now allows `httpBody` only in the two GraphQL clients, in all of `App/Sources` and the package sources.*
- The `TokenProvider` alias still exists three times; a file that imports all adapters sees three (ADR 0022, ADR 0024). The app never names one.
- No behaviour changed and no existing test was weakened. Tests of the moved code moved with it; where an adapter's test covers the same behaviour through the client, it stays.
- A fix to the slots, the backoff, the redirect refusal or `concurrently` is now made once.
