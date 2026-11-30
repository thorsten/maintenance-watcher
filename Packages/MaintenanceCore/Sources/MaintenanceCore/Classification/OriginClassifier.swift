/// Decides whether a pull request is a dependency update and where it comes from.
///
/// Rules are checked in the order of the specification; the first match sets the origin.
public enum OriginClassifier {
    /// Returns `nil` when no rule matches: the pull request is not a dependency update and is never shown.
    public static func origin(of snapshot: PullRequestSnapshot, rules: ClassificationRules = .default) -> Origin? {
        if isAgent(snapshot, rules: rules) { return .agent }
        if isDependabot(snapshot) { return .dependabot }
        if isRenovate(snapshot, rules: rules) {
            // Renovate's onboarding pull request adds its configuration. It updates no dependency (ADR 0012).
            return isRenovateOnboarding(snapshot) ? nil : .renovate
        }
        if hasLabel(snapshot, rules.dependenciesLabel) { return .unknown }
        return nil
    }

    private static func isAgent(_ snapshot: PullRequestSnapshot, rules: ClassificationRules) -> Bool {
        hasLabel(snapshot, rules.agentLabel) || hasBranchPrefix(snapshot, rules.agentBranchPrefix)
    }

    private static func isDependabot(_ snapshot: PullRequestSnapshot) -> Bool {
        isBot(snapshot.author, named: "dependabot") || hasBranchPrefix(snapshot, "dependabot/")
    }

    private static func isRenovate(_ snapshot: PullRequestSnapshot, rules: ClassificationRules) -> Bool {
        let author = snapshot.author.lowercased()
        return isBot(snapshot.author, named: "renovate")
            || rules.renovateAccounts.contains { !$0.isEmpty && $0.lowercased() == author }
            || hasBranchPrefix(snapshot, "renovate/")
    }

    /// Renovate's defaults: branch `renovate/configure`, title "Configure Renovate".
    private static func isRenovateOnboarding(_ snapshot: PullRequestSnapshot) -> Bool {
        snapshot.headBranch == "renovate/configure"
            || TitleParser.cleaned(snapshot.title).lowercased() == "configure renovate"
    }

    /// Platforms report an app's login with or without the `[bot]` suffix, depending on the API.
    private static func isBot(_ login: String, named name: String) -> Bool {
        let login = login.lowercased()
        return login == name || login == "\(name)[bot]"
    }

    static func hasLabel(_ snapshot: PullRequestSnapshot, _ label: String) -> Bool {
        guard !label.isEmpty else { return false }
        let wanted = label.lowercased()
        return snapshot.labels.contains { $0.lowercased() == wanted }
    }

    /// An empty prefix never matches; otherwise it would match every branch.
    private static func hasBranchPrefix(_ snapshot: PullRequestSnapshot, _ prefix: String) -> Bool {
        !prefix.isEmpty && snapshot.headBranch.hasPrefix(prefix)
    }
}
