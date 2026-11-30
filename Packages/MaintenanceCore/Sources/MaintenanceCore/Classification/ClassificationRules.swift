/// The configurable part of the classification rules (`docs/SPEC.md`, "Classification rules").
public struct ClassificationRules: Hashable, Codable, Sendable {
    /// Agent convention, level 1: the label that marks an agent-prepared pull request.
    public var agentLabel: String
    /// Agent convention, level 1: the head branch prefix of an agent-prepared pull request.
    public var agentBranchPrefix: String
    /// Logins of self-hosted Renovate accounts, in addition to `renovate[bot]`.
    public var renovateAccounts: [String]
    /// The label that marks a dependency update of unknown origin.
    public var dependenciesLabel: String
    /// The label that marks a security update.
    public var securityLabel: String

    public init(
        agentLabel: String = "maintenance-agent",
        agentBranchPrefix: String = "maintenance/",
        renovateAccounts: [String] = [],
        dependenciesLabel: String = "dependencies",
        securityLabel: String = "security"
    ) {
        self.agentLabel = agentLabel
        self.agentBranchPrefix = agentBranchPrefix
        self.renovateAccounts = renovateAccounts
        self.dependenciesLabel = dependenciesLabel
        self.securityLabel = securityLabel
    }

    public static let `default` = ClassificationRules()
}
