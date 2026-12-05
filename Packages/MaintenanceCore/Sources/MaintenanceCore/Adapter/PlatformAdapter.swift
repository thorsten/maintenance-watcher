import Foundation

/// The contract between the core and a hosting platform.
///
/// The protocol has no write methods. This is deliberate and must stay so:
/// Maintenance Watcher never writes to a hosting platform.
public protocol PlatformAdapter: Sendable {
    var platform: Platform { get }
    func checkAuth() async throws -> AccountInfo
    /// One refresh: the open dependency updates of the scope, and what the adapter found out while reading them.
    /// Both come from the same run, so two refreshes at the same time never see each other's findings.
    func refresh(in scope: Scope) async throws -> RefreshResult
}

extension PlatformAdapter {
    /// The list of a refresh, for a caller that does not need its diagnostics.
    public func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        try await refresh(in: scope).updates
    }
}

/// What one refresh returns.
public struct RefreshResult: Hashable, Sendable {
    public var updates: [UpdatePullRequest]
    /// `nil` when the adapter has nothing to explain.
    public var diagnostics: RefreshDiagnostics?

    public init(updates: [UpdatePullRequest], diagnostics: RefreshDiagnostics? = nil) {
        self.updates = updates
        self.diagnostics = diagnostics
    }
}

/// The account that the adapter is authenticated as.
public struct AccountInfo: Hashable, Codable, Sendable {
    public let login: String
    public let displayName: String?

    public init(login: String, displayName: String? = nil) {
        self.login = login
        self.displayName = displayName
    }
}

/// Which repositories a refresh covers (F1).
///
/// With no owners given, the adapter discovers them: the account itself and every organisation it is a member of.
public struct Scope: Hashable, Codable, Sendable {
    /// Owners (accounts and organisations) to search. Empty means: discover them.
    public var owners: [String]
    /// Discovered owners that are switched off.
    public var excludedOwners: [String]
    /// Single repositories that are searched in addition to the owners.
    public var extraRepositories: [RepositoryRef]
    public var includeForks: Bool
    public var includeArchived: Bool

    public init(
        owners: [String] = [],
        excludedOwners: [String] = [],
        extraRepositories: [RepositoryRef] = [],
        includeForks: Bool = false,
        includeArchived: Bool = false
    ) {
        self.owners = owners
        self.excludedOwners = excludedOwners
        self.extraRepositories = extraRepositories
        self.includeForks = includeForks
        self.includeArchived = includeArchived
    }

    public static let `default` = Scope()
}

/// The API budget an adapter last saw. The scheduler stretches its interval when it runs low.
public struct RateLimitStatus: Hashable, Codable, Sendable {
    public let limit: Int
    public let remaining: Int
    public let resetAt: Date

    public init(limit: Int, remaining: Int, resetAt: Date) {
        self.limit = limit
        self.remaining = remaining
        self.resetAt = resetAt
    }

    /// Less than a tenth of the budget is left.
    public var isLow: Bool { remaining * 10 < limit }
}

/// Adapters whose platform has a request budget report it here.
public protocol RateLimitReporting: Sendable {
    /// `nil` until the first successful request.
    func rateLimitStatus() async -> RateLimitStatus?
}

/// Every failure an adapter may report. Messages must never contain a token.
public enum AdapterError: Error, Hashable, Sendable {
    case auth
    case rateLimited(resetAt: Date?)
    case network
    case unexpected(String)
}

/// Adapters that can list the owners a refresh would search by default: the account itself and the
/// organisations it is a member of. Settings uses it to offer each owner as a switch (F1).
public protocol OwnerDiscovering: Sendable {
    func discoverOwners() async throws -> [String]
}

/// What a refresh found out besides the list, for the Diagnostics panel. Platform-neutral; it contains
/// no token and no pull request body.
public struct RefreshDiagnostics: Hashable, Sendable {
    /// The owners that were searched.
    public var owners: [String] = []
    public var requestCount = 0
    /// How many repositories had their pull requests read. `nil` when the adapter does not count them; an
    /// adapter that reads per repository sets it, so a heavy account is visible next to `requestCount`.
    public var repositoriesRead: Int?
    /// All open pull requests the search found, updates or not.
    public var fetchedPullRequests = 0
    public var updatePullRequests = 0
    /// Pull requests that were dropped because their data was malformed or pointed to another host.
    public var skippedPullRequests = 0
    /// `false` when security alerts could not be read; the `security` label is the fallback then.
    /// `nil` when there was nothing to read.
    public var securityAlertsReadable: Bool?
    /// Messages of errors that the platform sent together with data, for example for an organisation
    /// that requires single sign-on.
    public var partialErrors: [String] = []
    /// Agent-prepared pull requests in the list.
    public var agentPullRequests = 0
    /// How many of them carry a valid status comment of the agent (agent convention, level 2).
    public var agentStatusComments = 0
    /// `false` when the comments of agent-prepared pull requests could not be read; they are shown without
    /// a status then. `nil` when there was nothing to read.
    public var agentCommentsReadable: Bool?
    /// Whether the token could also write. `nil` when the platform does not say.
    public var tokenCanWrite: Bool?

    public init() {}
}
