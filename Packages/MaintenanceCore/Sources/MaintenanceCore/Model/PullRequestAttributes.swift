/// One package change inside an update pull request.
public struct PackageUpdate: Hashable, Codable, Sendable {
    /// composer, npm, cargo, github-actions, docker, ...
    public let ecosystem: String?
    public let name: String
    public let from: String?
    public let to: String?

    public init(ecosystem: String?, name: String, from: String?, to: String?) {
        self.ecosystem = ecosystem
        self.name = name
        self.from = from
        self.to = to
    }
}

public enum UpdateType: String, CaseIterable, Codable, Sendable {
    case major, minor, patch, digest, unknown
}

/// Who opened the update pull request.
public enum Origin: String, CaseIterable, Codable, Sendable {
    case dependabot, renovate, agent, unknown
}

public enum CIStatus: String, CaseIterable, Codable, Sendable {
    case passing, failing, pending, none
}

/// The owner's review state of a pull request.
public enum ReviewState: String, CaseIterable, Codable, Sendable {
    case approved, changesRequested, reviewRequired, none
}

public enum Mergeable: String, CaseIterable, Codable, Sendable {
    case clean, conflicting, unknown
}

/// Information from the agent convention (`docs/SPEC.md`, "Agent convention").
///
/// Level 1 only marks a pull request as agent-prepared; `result` stays `nil` then.
/// Level 2 (milestone M6) fills it from the agent's status comment.
public struct AgentInfo: Hashable, Codable, Sendable {
    public enum Result: String, CaseIterable, Codable, Sendable {
        case ready
        case needsAttention = "needs-attention"
        case failed
    }

    public let result: Result?

    public init(result: Result? = nil) {
        self.result = result
    }
}
