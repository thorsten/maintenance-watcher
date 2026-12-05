import Foundation

/// An adapter that returns a fixed list and never touches the network.
///
/// It backs the `--mock` launch argument, every SwiftUI preview and the view model tests.
public struct MockAdapter: PlatformAdapter {
    public let platform: Platform = .gitHub
    public let account: AccountInfo
    public let pullRequests: [UpdatePullRequest]
    /// When set, every call throws this error instead of returning data.
    public let error: AdapterError?

    public init(
        pullRequests: [UpdatePullRequest],
        account: AccountInfo = AccountInfo(login: "octocat", displayName: "Mock Account"),
        error: AdapterError? = nil
    ) {
        self.pullRequests = pullRequests
        self.account = account
        self.error = error
    }

    /// The standard mock: the varied sample list, with ages counted back from `now`.
    public init(now: Date = Date()) {
        self.init(pullRequests: MockData.pullRequests(now: now))
    }

    /// No open update pull requests.
    public static let empty = MockAdapter(pullRequests: [])

    /// Every call fails with `error`.
    public static func failing(_ error: AdapterError = .network) -> MockAdapter {
        MockAdapter(pullRequests: [], error: error)
    }

    public func checkAuth() async throws -> AccountInfo {
        if let error { throw error }
        return account
    }

    public func refresh(in scope: Scope) async throws -> RefreshResult {
        if let error { throw error }
        return RefreshResult(updates: pullRequests)
    }
}
