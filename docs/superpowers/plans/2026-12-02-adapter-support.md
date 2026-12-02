# Shared Adapter Support Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The helper code that is the same in the GitHub, GitLab and Azure DevOps adapters exists once, with no change in behaviour.

**Architecture:** A new package target `AdapterSupport` (Foundation only, depends on `MaintenanceCore`, not a product) holds the helpers with `package` access. The three adapter targets depend on it and delete their copies. The call that sends a request stays in each client, so the read-only check keeps its rules.

**Tech Stack:** Swift 6 (`package` access), Foundation only in the package (builds on Linux), Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-02-adapter-support-design.md`

## Global Constraints

- No change in behaviour. No existing test is weakened; a test may only move with the code it tests, or change the name it calls.
- The adapters' public interface and the app do not change. `public typealias TokenProvider` stays in each adapter.
- `AdapterSupport` sends no request: no `.data(for:`, `.bytes(for:`, `dataTask(`, upload or download call, no `httpMethod`, no `httpBody`. Requests leave the app only in `GitHubAdapter/GraphQLClient.swift`, `GitLabAdapter/GraphQLClient.swift`, `AzureDevOpsAdapter/RESTClient.swift` and Sparkle.
- `scripts/check-read-only.sh` forbids what it forbids today; nothing is removed from it and `AdapterSupport` is not added to its list of files that may send.
- Inside `Sources/AzureDevOpsAdapter` the strings `httpMethod`, `httpBody`, `"POST"`, `"PUT"`, `"PATCH"`, `"DELETE"` still do not occur.
- `AdapterSupport` imports Foundation only (`FoundationNetworking` behind `#if canImport`), holds no knowledge of a platform, and builds and passes `swift test` on Linux.
- Declarations in `AdapterSupport` are `package`, not `public`.
- `Envelope` and `GraphQLError` stay per adapter (GitHub's error has a `type`).
- SwiftLint limits: line 120, function body 50, type body 250, file 400, identifiers 3 to 40 characters.
- Test-first for new tests. No test touches the network.
- Conventional Commits, subject at most 72 characters, no `Co-Authored-By` trailer. Never push, never tag. `CHANGELOG.md` is not edited by hand.
- After every task: `scripts/check.sh` ends with `All checks passed.`, and the Linux check passes:
  `docker run --rm -v "$PWD":/src:ro swift:6.3-noble bash -c 'cp -r /src/Packages /tmp/P && rm -rf /tmp/P/MaintenanceCore/.build && cd /tmp/P/MaintenanceCore && swift test 2>&1 | grep -E "error:|✘|Test run with"'`

## Review Focus

- The order of the steps around a request must stay: blocked check, then the token is read, then the slot is taken, then the blocked check again, then the request is sent; the slot is freed on every path, also when the second check or the request throws. Task 2 pins this with `RequestGateTests` and the clients' existing tests.
- A waiter must get the slot in the order it asked, and a slot must never leak when a task is cancelled while it waits. Task 2, `RequestGateTests`.
- `concurrently` must return results in the order of the inputs, never run more than `limit` at once, and end with the first error. Task 1, `ConcurrentlyTests`.
- A limit of 0 or less must not loop forever or crash (`stride` by 0 traps). Today the adapters' limits guard this; the shared function treats a limit below 1 as 1. Task 1, `ConcurrentlyTests`.
- Xcode must build the package with `package` access for the app target (`scripts/check.sh` runs `xcodebuild`). Task 1, step 6.

---

### Task 1: The target, `concurrently`, `RedirectRefusal`, the GraphQL body types and `shortened`

**Files:**
- Modify: `Packages/MaintenanceCore/Package.swift`
- Create: `Packages/MaintenanceCore/Sources/AdapterSupport/Concurrently.swift`, `RedirectRefusal.swift`, `GraphQLRequest.swift`, `ServerMessage.swift`
- Create: `Packages/MaintenanceCore/Tests/AdapterSupportTests/ConcurrentlyTests.swift`, `RedirectRefusalTests.swift`, `GraphQLRequestTests.swift`, `ServerMessageTests.swift`
- Modify: the three `…Adapter+Requests.swift` and their callers of `concurrently`; `GitHubAdapter/GraphQLClient.swift`, `GitLabAdapter/GraphQLClient.swift`, `AzureDevOpsAdapter/RESTClient.swift`
- Modify: `scripts/test-read-only.sh`

**Interfaces:**
- Produces (all in module `AdapterSupport`):

```swift
package func concurrently<Input: Sendable, Output: Sendable>(
    _ inputs: [Input], limit: Int,
    _ work: @escaping @Sendable (Input) async throws -> Output
) async throws -> [Output]

package final class RedirectRefusal: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    package override init()
    package static func followUp(for redirect: URLRequest) -> URLRequest?   // always nil
}

package struct GraphQLRequest: Encodable {
    package var query: String
    package var variables: [String: GraphQLValue]
    package init(query: String, variables: [String: GraphQLValue])
}
package enum GraphQLValue: Encodable, Hashable   // the cases and the encoding of today's two copies

package enum ServerMessage {
    package static func shortened(_ message: String) -> String   // first line, cut to 200 characters plus "…"
}
```

- [ ] **Step 1: Add the targets to `Package.swift`**

`.target(name: "AdapterSupport", dependencies: ["MaintenanceCore"])`, the three adapters depend on `["MaintenanceCore", "AdapterSupport"]`, `.testTarget(name: "AdapterSupportTests", dependencies: ["AdapterSupport"])`. No new product.

- [ ] **Step 2: Write the failing tests**

`ConcurrentlyTests`: results come in input order when later inputs finish first; with `limit: 2` and six inputs a counter never sees more than two running; the first thrown error ends the call and is the error thrown; an empty input returns `[]`; `limit: 0` and `limit: -1` behave like `limit: 1`.
`RedirectRefusalTests`: `followUp(for:)` is nil for another host and for the same host; the delegate method calls its completion handler with nil (move the two existing tests from `GitLabAdapterTests/ClientTests.swift` and `AzureDevOpsAdapterTests/ClientTests.swift`; one copy here, and each adapter keeps its test that a 3xx answer through the client is not followed).
`GraphQLRequestTests`: a request with one value of every `GraphQLValue` case encodes to the JSON the clients send today (compare decoded JSON objects, not strings).
`ServerMessageTests`: one line unchanged; several lines give the first; 201 characters give 200 plus "…"; an empty message gives "".

- [ ] **Step 3: Run them and see them fail**

Run: `swift test --package-path Packages/MaintenanceCore --filter AdapterSupportTests`
Expected: does not compile, the names do not exist.

- [ ] **Step 4: Move the code into `AdapterSupport`**

Move, do not rewrite: take the bodies from today's copies. `concurrently` gets `limit` as a parameter and uses `max(limit, 1)`.

- [ ] **Step 5: Delete the copies and use the shared code**

In each adapter: `import AdapterSupport`; the adapter's own `concurrently` method is removed and each caller passes `limit: limits.maxConcurrentRequests`; the clients drop `RedirectRefusal`, `GraphQLRequest`, `GraphQLValue` and `shortened` and call the shared ones. Where the app or a test names one of the moved types, it imports `AdapterSupport` only if it must; the app must not need it.

- [ ] **Step 6: One more case in `scripts/test-read-only.sh`**

A new case: a file `Extra.swift` in the copied `Sources/AdapterSupport` with a line `let (data, _) = try await session.data(for: request)` makes `scripts/check-read-only.sh` fail; a line with `request.httpMethod = "POST"` there makes it fail too. Fix the script's copy of `App` on the way: copy `App/Sources` explicitly instead of `cp -R App … || true`.

- [ ] **Step 7: Run everything**

Run: `scripts/check.sh` — expected last line `All checks passed.` (it builds the app with `xcodebuild`, which proves `package` access works there). Then the Linux check from Global Constraints — expected `Test run with … passed`.

- [ ] **Step 8: Commit**

`refactor(adapters): share concurrently, the redirect refusal and GraphQL bodies`

### Task 2: `RequestGate`

**Files:**
- Create: `Packages/MaintenanceCore/Sources/AdapterSupport/RequestGate.swift`
- Create: `Packages/MaintenanceCore/Tests/AdapterSupportTests/RequestGateTests.swift`
- Modify: `GitHubAdapter/GraphQLClient.swift`, `GitLabAdapter/GraphQLClient.swift`, `AzureDevOpsAdapter/RESTClient.swift`

**Interfaces:**
- Consumes: nothing from Task 1.
- Produces:

```swift
package actor RequestGate {
    package static let defaultBackoff: TimeInterval   // 60
    package static let longestBackoff: TimeInterval   // 3600
    package init(maxConcurrentRequests: Int, now: @escaping @Sendable () -> Date)
    /// Throws `AdapterError.rateLimited(resetAt:)` while a block lies in the future.
    package func checkOpen() throws
    /// Waits for a slot, checks the block again, runs `work`, and frees the slot on every path.
    package func withSlot<Output: Sendable>(
        _ work: @Sendable () async throws -> Output
    ) async throws -> Output
    /// Remembers the block and returns the error to throw.
    package func block(until resetAt: Date) -> AdapterError
}
```

Each client's request method becomes: `try await gate.checkOpen()`, build the request (reads the token), `try await gate.withSlot { send, check status, decode }`. `blockedUntil`, `inFlight`, `waiting`, `acquireSlot`, `releaseSlot`, `block(until:)` and the backoff constants leave the clients.

- [ ] **Step 1: Write the failing tests** (`RequestGateTests`)

With `maxConcurrentRequests: 2` and five pieces of work that each wait on a signal, never more than two run, and they start in the order they asked; work that throws frees its slot (the next waiter runs); `block(until:)` returns `.rateLimited(resetAt:)` with that date, after it `checkOpen()` throws the same until the injected clock passes the date, then it does not; a block set while work waits for a slot makes that work throw `.rateLimited` without running, and its slot is free afterwards; `maxConcurrentRequests: 0` behaves like 1; `defaultBackoff == 60` and `longestBackoff == 3600`.

- [ ] **Step 2: Run them and see them fail**

Run: `swift test --package-path Packages/MaintenanceCore --filter RequestGateTests`
Expected: does not compile.

- [ ] **Step 3: Implement `RequestGate`**

The slot code and the block code are today's, moved. `withSlot` is an isolated method: take the slot, `defer` the release, `try checkOpen()`, `return try await work()`.

- [ ] **Step 4: Use it in the three clients**

Keep each client's order of steps (see Review Focus). GitHub's client has no `longestBackoff` today; it keeps using only what it used. If a client's timing test (`maxActive == 2`) or any other existing test fails because the gate is its own actor, stop and report it instead of changing the test: the design allows keeping the state in the client and sharing only functions, and the coordinator decides.

- [ ] **Step 5: Run everything**

Run: `scripts/check.sh` — expected last line `All checks passed.`; then the Linux check.

- [ ] **Step 6: Commit**

`refactor(adapters): share the request slots and the rate limit block`

### Task 3: Documentation

**Files:**
- Create: `docs/adr/0025-adapter-support.md`
- Modify: `docs/adr/README.md`, `docs/adr/0022-gitlab-adapter.md` (the consequence about the duplicated client logic), `docs/adr/0024-azure-devops-adapter.md` (call 12 and the consequence about the third copy), `AGENTS.md` (layout table; the boundary bullet that names where requests leave the app, if it lists targets)
- Check and change only if they name the duplicated helpers: `docs/SPEC.md`, `docs/GITHUB-QUERIES.md`, `docs/GITLAB-QUERIES.md`, `docs/AZURE-DEVOPS-REQUESTS.md`

- [ ] **Step 1: Write ADR 0025** in the form of ADR 0022: context (three copies, put off twice, both adapters accepted on 2 December 2026), the decision (approach 1 of the design, with the two rejected approaches and why), what moved and what stayed per adapter and why (`TokenProvider`, `Envelope`, `GraphQLError`, the sending call), the calls of the author from the design, what the build changed against the design (read `git log` and the code), consequences (about fifteen lines of sending code stay threefold; one more actor on the path of a request).
- [ ] **Step 2: Close the notes** in ADR 0022 and ADR 0024 with one sentence each that points to ADR 0025; add the README row; add the layout row for `Packages/MaintenanceCore/Sources/AdapterSupport` to `AGENTS.md`.
- [ ] **Step 3: Run** `scripts/check.sh` — expected last line `All checks passed.`
- [ ] **Step 4: Commit** `docs: record the shared adapter support code (ADR 0025)`
