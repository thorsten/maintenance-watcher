# 0028: A refresh returns its findings, and the adapters say how an account is set up

- Status: accepted (owner decision, 5 December 2026; written by a coding agent after a code review on 3 December 2026)
- Changes the specification's "Adapter contract". Completes ADR 0025 (shared support code) and ADR 0021 (accounts).

## Context

Three findings of the review were about the border between the adapters and the rest.

1. **Diagnostics were a side channel.** `listUpdatePullRequests` returned the list; what the refresh found out (owners, request count, partial errors, whether the token can write) was kept in an actor inside the adapter and read afterwards through `DiagnosticsReporting`. A scheduled refresh and the refresh of a Diagnostics run can use one adapter at the same time. Then one read the other's findings, and the request count, taken as the difference of a counter in the client, held the requests of both.
2. **Platform knowledge had moved into the app.** `AccountSettings.swift` knew the host of Azure DevOps, the `_git` form of its repository addresses, GitLab's path rules (a second copy of the adapter's), which platform can use `gh` and which reports alerts. The rule for a host name existed three times: in the two GraphQL clients and in `GitHubCLI`.
3. **Two failures were recognised by their message.** The GitLab adapter compared the text of an `AdapterError.unexpected` to find a refused query, the Azure DevOps adapter the beginning of one to find a 404. A server message with the same words would have been taken for either.

## Decision

### `refresh(in:)` returns the list and the diagnostics together

```swift
public protocol PlatformAdapter: Sendable {
    var platform: Platform { get }
    func checkAuth() async throws -> AccountInfo
    func refresh(in scope: Scope) async throws -> RefreshResult
}

public struct RefreshResult: Hashable, Sendable {
    public var updates: [UpdatePullRequest]
    public var diagnostics: RefreshDiagnostics?
}
```

`listUpdatePullRequests(in:)` stays as an extension that returns `refresh(in:).updates`. `DiagnosticsReporting`, and the stores inside the three adapters, are gone. The protocol still has no write method.

`AccountState` keeps the diagnostics of the refresh that fetched its list, in memory only. A Diagnostics run uses the result of its own refresh. Whether a token can write comes from that run, or, when the run could not refresh, from the account's last refresh.

### Each refresh counts its own requests

`RequestTally` in `AdapterSupport` counts on a task-local value. An adapter runs its refresh inside `RequestTally.counting`, and its client notes every request it sends. Child tasks belong to the refresh that started them. The tally sends nothing, so `AdapterSupport` still sends no request.

### `AccountRules`: the adapter says how an account is set up

`MaintenanceCore` defines `AccountRules`: the platform's fixed host if it has one, whether the login names an organisation, whether the platform's command-line tool can supply the token, whether it reports alerts and rights, what a valid login is, and how an entry of "extra repositories" becomes a `RepositoryRef`. Each adapter exports its own as `accountRules`. `AdapterFactory`, the one place that knows which adapter belongs to which platform, hands them to the app. `AppSettings.Account` asks them; it holds no host, no path rule and no address form any more.

`HostName.isValid` in `MaintenanceCore` is the one rule for a host name: ASCII letters, digits, dots and hyphens, starting with a letter or a digit. The settings form, the argument of `gh` and the two GraphQL clients use it.

### Failures a caller tells apart have a type

Inside an adapter target, a refused GitLab query is `GraphQLClient.TooComplex` and an Azure DevOps 404 is `RESTClient.NotFoundError`, each thrown only for a caller that asked for it, like `ForbiddenError` before. Every other caller, and everything outside the adapter, still gets an `AdapterError`.

## Consequences

- An adapter keeps nothing between two refreshes except its client's rate limit state. Two refreshes of one adapter at the same time return their own findings and their own request count.
- What stays in the app by platform is wording: which text explains a platform's token, its host field or what it does not report. Those are choices among `L10n` keys by `Platform`, a type of the domain model. `GitHubCLI` keeps its own check of a login, because that check guards a command-line argument.
- An account of a platform this version does not know is never refreshed. Its login and its extra repositories are checked by GitHub's rules, as before.
- The clients of GitHub and GitLab now refuse a host that starts with a dot or a hyphen. The settings form refused it before.

## Evidence

- `RequestTallyTests`; `GitLabAdapterTests.diagnosticsOfConcurrentRefreshes`; `AccountRefreshTests.keepsDiagnostics`.
- `AccountRulesTests` in each adapter test target, `HostNameTests`.
- `ClientTests` of the GitLab adapter (`complexityForACallerThatAsks`, `complexityLookalike`), `ClientLimitTests` of the Azure DevOps adapter (`notFoundForACallerThatAsks`).
