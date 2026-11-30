import MaintenanceCore

/// The GitHub adapter. All knowledge about GitHub lives in this target.
///
/// Milestone M0 ships only the type, so that the package layout and the app wiring exist.
/// It performs no network request; every call reports that the adapter is not implemented.
/// Authentication, the GraphQL query and error mapping arrive in milestone M2.
public struct GitHubAdapter: PlatformAdapter {
    public static let defaultHost = "github.com"
    static let notImplemented = "The GitHub adapter is not implemented yet. Start the app with --mock."

    public let platform: Platform = .gitHub
    public let host: String

    public init(host: String = GitHubAdapter.defaultHost) {
        self.host = host
    }

    public func checkAuth() async throws -> AccountInfo {
        throw AdapterError.unexpected(Self.notImplemented)
    }

    public func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        throw AdapterError.unexpected(Self.notImplemented)
    }
}
