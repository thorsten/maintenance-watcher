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

/// Which repositories a refresh covers.
///
/// An empty scope means the adapter's default: the account itself and every organisation it is a member of.
public struct Scope: Hashable, Codable, Sendable {
    /// Owners (accounts and organisations) to search. Empty means the adapter's default.
    public let owners: [String]
    /// Single repositories that are searched in addition to the owners.
    public let extraRepositories: [RepositoryRef]

    public init(owners: [String] = [], extraRepositories: [RepositoryRef] = []) {
        self.owners = owners
        self.extraRepositories = extraRepositories
    }

    public static let `default` = Scope()
}

/// Every failure an adapter may report. Messages must never contain a token.
public enum AdapterError: Error, Hashable, Sendable {
    case auth
    case rateLimited(resetAt: Date?)
    case network
    case unexpected(String)
}
