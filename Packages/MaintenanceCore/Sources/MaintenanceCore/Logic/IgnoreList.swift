/// Repositories and packages the owner has hidden (F10). Hidden items are not shown and do not count.
public struct IgnoreList: Hashable, Codable, Sendable {
    /// Repositories as `owner/name`. Compared without regard to case.
    public var repositories: [String]
    /// Package names, exactly as the list shows them.
    public var packages: [String]

    public init(repositories: [String] = [], packages: [String] = []) {
        self.repositories = repositories
        self.packages = packages
    }

    public static let empty = IgnoreList()

    /// A pull request is hidden when its repository is ignored, or when every package it updates is ignored.
    /// A grouped update with at least one package that is not ignored stays visible.
    public func hides(_ pullRequest: UpdatePullRequest) -> Bool {
        let fullName = pullRequest.repository.fullName.lowercased()
        if repositories.contains(where: { $0.lowercased() == fullName }) { return true }
        guard !pullRequest.updates.isEmpty, !packages.isEmpty else { return false }
        let ignored = Set(packages)
        return pullRequest.updates.allSatisfy { ignored.contains($0.name) }
    }

    public func visible(_ pullRequests: [UpdatePullRequest]) -> [UpdatePullRequest] {
        pullRequests.filter { !hides($0) }
    }
}
