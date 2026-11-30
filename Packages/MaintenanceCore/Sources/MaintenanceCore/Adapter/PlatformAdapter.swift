import Foundation

/// The contract between the core and a hosting platform.
///
/// The protocol has no write methods. This is deliberate and must stay so:
/// Maintenance Watcher never writes to a hosting platform.
public protocol PlatformAdapter: Sendable {
    var platform: Platform { get }
    func checkAuth() async throws -> AccountInfo
    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest]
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
