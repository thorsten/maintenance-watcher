/// Decides whether a pull request is a dependency update and where it comes from.
///
/// Rules are checked in the order of the specification; the first match sets the origin.
public enum OriginClassifier {
    /// Returns `nil` when no rule matches: the pull request is not a dependency update and is never shown.
    public static func origin(of snapshot: PullRequestSnapshot, rules: ClassificationRules = .default) -> Origin? {
        origin(
            author: snapshot.author,
            headBranch: snapshot.headBranch,
            labels: snapshot.labels,
            title: snapshot.title,
            rules: rules,
            isFromFork: snapshot.isFromFork
        )
    }

    /// The same decision from the fields it depends on. An adapter can use it to decide early which
    /// pull requests are worth fetching in full. `isFromFork` says that the head branch is not in the
    /// repository itself; the branch rules do not apply then.
    public static func origin(
        author: String,
        headBranch: String,
        labels: [String],
        title: String,
        rules: ClassificationRules = .default,
        isFromFork: Bool = false
    ) -> Origin? {
        // Anyone can open a pull request from a fork and name its branch freely, so only a branch in the
        // repository itself can set an origin. The author and the labels count for every pull request.
        let ownBranch = isFromFork ? "" : headBranch
        if contains(labels, rules.agentLabel) || hasPrefix(ownBranch, rules.agentBranchPrefix) { return .agent }
        if isBot(author, named: "dependabot") || hasPrefix(ownBranch, "dependabot/") { return .dependabot }
        let isRenovate =
            isBot(author, named: "renovate")
            || rules.renovateAccounts.contains { !$0.isEmpty && $0.lowercased() == author.lowercased() }
            || hasPrefix(ownBranch, "renovate/")
        if isRenovate {
            // Renovate's onboarding pull request adds its configuration. It updates no dependency (ADR 0012).
            // Its defaults: branch `renovate/configure`, title "Configure Renovate".
            let isOnboarding =
                headBranch == "renovate/configure" || TitleParser.cleaned(title).lowercased() == "configure renovate"
            return isOnboarding ? nil : .renovate
        }
        if contains(labels, rules.dependenciesLabel) { return .unknown }
        return nil
    }

    /// Platforms report an app's login with or without the `[bot]` suffix, depending on the API.
    private static func isBot(_ login: String, named name: String) -> Bool {
        let login = login.lowercased()
        return login == name || login == "\(name)[bot]"
    }

    /// Labels are compared without regard to case. An empty label never matches.
    static func contains(_ labels: [String], _ label: String) -> Bool {
        guard !label.isEmpty else { return false }
        let wanted = label.lowercased()
        return labels.contains { $0.lowercased() == wanted }
    }

    /// An empty prefix never matches; otherwise it would match every branch.
    private static func hasPrefix(_ branch: String, _ prefix: String) -> Bool {
        !prefix.isEmpty && branch.hasPrefix(prefix)
    }
}
