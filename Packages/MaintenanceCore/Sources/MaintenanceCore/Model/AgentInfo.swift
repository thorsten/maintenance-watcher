import Foundation

/// Information from the agent convention (`docs/AGENT-CONVENTION.md`).
///
/// Level 1 only marks a pull request as agent-prepared; every field stays empty then.
/// Level 2 fills them from the agent's status comment. All of it is untrusted text from a repository.
public struct AgentInfo: Hashable, Codable, Sendable {
    public enum Result: String, CaseIterable, Codable, Sendable {
        case ready
        case needsAttention = "needs-attention"
        case failed
    }

    public let result: Result?
    public let runID: String?
    /// Numbers of bot pull requests in the same repository that this one replaces.
    public let supersedes: [Int]
    public let startedAt: Date?
    public let finishedAt: Date?
    /// Shown as given. Never summed, never presented as a bill.
    public let costUSD: Double?
    /// Plain text.
    public let summary: String?

    public init(
        result: Result? = nil,
        runID: String? = nil,
        supersedes: [Int] = [],
        startedAt: Date? = nil,
        finishedAt: Date? = nil,
        costUSD: Double? = nil,
        summary: String? = nil
    ) {
        self.result = result
        self.runID = runID
        self.supersedes = supersedes
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.costUSD = costUSD
        self.summary = summary
    }

    /// True when the agent reported that it could not finish, or failed. The row shows a warning then.
    public var isWarning: Bool {
        result == .needsAttention || result == .failed
    }

    /// How long the run took, when both times are known and in order.
    public var duration: TimeInterval? {
        guard let startedAt, let finishedAt, finishedAt >= startedAt else { return nil }
        return finishedAt.timeIntervalSince(startedAt)
    }

    private enum CodingKeys: String, CodingKey {
        case result, runID, supersedes, startedAt, finishedAt, costUSD, summary
    }

    /// A list cached by a version before level 2 carries `result` only; everything else is optional here.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        result = try container.decodeIfPresent(Result.self, forKey: .result)
        runID = try container.decodeIfPresent(String.self, forKey: .runID)
        supersedes = try container.decodeIfPresent([Int].self, forKey: .supersedes) ?? []
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        finishedAt = try container.decodeIfPresent(Date.self, forKey: .finishedAt)
        costUSD = try container.decodeIfPresent(Double.self, forKey: .costUSD)
        summary = try container.decodeIfPresent(String.self, forKey: .summary)
    }
}
