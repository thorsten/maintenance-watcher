/// What the owner wants to see of the list (F6). A filter narrows the view; it never changes the menu
/// bar counter, which F5 defines without it.
public struct ListFilter: Hashable, Codable, Sendable {
    /// Empty means: every update type.
    public var updateTypes: Set<UpdateType>
    /// Empty means: every CI status.
    public var ciStatuses: Set<CIStatus>
    /// Empty means: every origin.
    public var origins: Set<Origin>
    public var securityOnly: Bool
    /// Matches repository and package names, without regard to case.
    public var text: String

    public init(
        updateTypes: Set<UpdateType> = [],
        ciStatuses: Set<CIStatus> = [],
        origins: Set<Origin> = [],
        securityOnly: Bool = false,
        text: String = ""
    ) {
        self.updateTypes = updateTypes
        self.ciStatuses = ciStatuses
        self.origins = origins
        self.securityOnly = securityOnly
        self.text = text
    }

    public static let none = ListFilter()

    /// True when the filter lets everything through.
    public var isEmpty: Bool {
        updateTypes.isEmpty && ciStatuses.isEmpty && origins.isEmpty && !securityOnly && needle.isEmpty
    }

    private var needle: String {
        text.trimmed.lowercased()
    }

    public func matches(_ pullRequest: UpdatePullRequest) -> Bool {
        if securityOnly && !pullRequest.isSecurity { return false }
        if !updateTypes.isEmpty && !updateTypes.contains(pullRequest.updateType) { return false }
        if !ciStatuses.isEmpty && !ciStatuses.contains(pullRequest.ci) { return false }
        if !origins.isEmpty && !origins.contains(pullRequest.origin) { return false }
        let needle = needle
        guard !needle.isEmpty else { return true }
        return pullRequest.repository.fullName.lowercased().contains(needle)
            || pullRequest.updates.contains { $0.name.lowercased().contains(needle) }
    }

    public func apply(to pullRequests: [UpdatePullRequest]) -> [UpdatePullRequest] {
        isEmpty ? pullRequests : pullRequests.filter(matches)
    }
}
