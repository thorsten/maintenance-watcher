import Foundation

/// One account to refresh: its adapter and the scope searched with it.
public struct AccountSource: Sendable {
    public let id: AccountID
    public let adapter: any PlatformAdapter
    public let scope: Scope

    public init(id: AccountID, adapter: any PlatformAdapter, scope: Scope) {
        self.id = id
        self.adapter = adapter
        self.scope = scope
    }
}

/// What the app knows about one account: its last list, when it was fetched, and how the last attempt went.
public struct AccountState: Hashable, Codable, Sendable {
    public var pullRequests: [UpdatePullRequest]
    public var fetchedAt: Date?
    /// Not encoded: an error does not survive a restart.
    public var error: AdapterError?
    /// Not encoded.
    public var rateLimit: RateLimitStatus?
    /// What the refresh that fetched the list found out. Not encoded; a failed refresh keeps the last one.
    public var diagnostics: RefreshDiagnostics?

    public init(
        pullRequests: [UpdatePullRequest] = [],
        fetchedAt: Date? = nil,
        error: AdapterError? = nil,
        rateLimit: RateLimitStatus? = nil,
        diagnostics: RefreshDiagnostics? = nil
    ) {
        self.pullRequests = pullRequests
        self.fetchedAt = fetchedAt
        self.error = error
        self.rateLimit = rateLimit
        self.diagnostics = diagnostics
    }

    private enum CodingKeys: String, CodingKey {
        case pullRequests = "pull_requests"
        case fetchedAt = "fetched_at"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pullRequests = try container.decode([UpdatePullRequest].self, forKey: .pullRequests)
        fetchedAt = try container.decodeIfPresent(Date.self, forKey: .fetchedAt)
        error = nil
        rateLimit = nil
        diagnostics = nil
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(pullRequests, forKey: .pullRequests)
        try container.encodeIfPresent(fetchedAt, forKey: .fetchedAt)
    }
}

/// Refreshes every account at the same time. A failed account keeps its last list and time. When the
/// surrounding task is cancelled, an account that was attempted keeps its state as it was.
public enum AccountRefresh {
    public static func run(
        _ sources: [AccountSource],
        previous: [AccountID: AccountState],
        now: @Sendable () -> Date
    ) async -> [AccountID: AccountState] {
        await withoutActuallyEscaping(now) { now in
            await withTaskGroup(of: (AccountID, AccountState).self) { group in
                for source in sources {
                    let before = previous[source.id] ?? AccountState()
                    let skip = isWaitingForReset(before, at: now())
                    group.addTask {
                        skip ? (source.id, before) : (source.id, await refresh(source, from: before, now: now))
                    }
                }
                var result: [AccountID: AccountState] = [:]
                for await (id, state) in group { result[id] = state }
                return result
            }
        }
    }

    /// A rate-limited account is not asked before its reset time. Without a reset time it is asked again.
    private static func isWaitingForReset(_ state: AccountState, at now: Date) -> Bool {
        guard case .rateLimited(let resetAt?) = state.error else { return false }
        return resetAt > now
    }

    private static func refresh(
        _ source: AccountSource,
        from before: AccountState,
        now: @Sendable () -> Date
    ) async -> AccountState {
        var state = before
        do {
            let result = try await source.adapter.refresh(in: source.scope)
            state.pullRequests = result.updates
            state.diagnostics = result.diagnostics
            state.fetchedAt = now()
            state.error = nil
        } catch let error as AdapterError {
            state.error = error
        } catch {
            state.error = .unexpected("Unexpected error.")
        }
        // A cancelled attempt is neither a success nor a failure: the account stays as it was.
        if Task.isCancelled { return before }
        state.rateLimit = await (source.adapter as? any RateLimitReporting)?.rateLimitStatus()
        return state
    }
}
