/// Turns what an adapter read into the domain model: classification, parsing, update type and security flag.
public enum PullRequestClassifier {
    /// Returns `nil` when the pull request is not a dependency update.
    public static func classify(
        _ snapshot: PullRequestSnapshot,
        rules: ClassificationRules = .default
    ) -> UpdatePullRequest? {
        guard let origin = OriginClassifier.origin(of: snapshot, rules: rules) else { return nil }
        let parsed = UpdateParser.parse(snapshot, origin: origin)
        return UpdatePullRequest(
            id: PullRequestID(platform: snapshot.platform, repository: snapshot.repository, number: snapshot.number),
            repository: snapshot.repository,
            number: snapshot.number,
            title: snapshot.title,
            webURL: snapshot.webURL,
            author: snapshot.author,
            createdAt: snapshot.createdAt,
            updatedAt: snapshot.updatedAt,
            isDraft: snapshot.isDraft,
            origin: origin,
            updates: parsed.map(\.update),
            updateType: UpdateType.highest(of: parsed.map(\.updateType)),
            isSecurity: isSecurity(snapshot, origin: origin, rules: rules),
            ci: snapshot.ci,
            review: snapshot.review,
            mergeable: snapshot.mergeable,
            agent: origin == .agent
                ? AgentStatusComment.info(author: snapshot.author, comments: snapshot.comments) : nil
        )
    }

    /// Keeps the dependency updates of a fetched list, in the given order.
    public static func classify(
        _ snapshots: [PullRequestSnapshot],
        rules: ClassificationRules = .default
    ) -> [UpdatePullRequest] {
        snapshots.compactMap { classify($0, rules: rules) }
    }

    static func isSecurity(_ snapshot: PullRequestSnapshot, origin: Origin, rules: ClassificationRules) -> Bool {
        if snapshot.hasLinkedSecurityAlert || OriginClassifier.contains(snapshot.labels, rules.securityLabel) {
            return true
        }
        // Renovate marks vulnerability fixes in the title.
        return origin == .renovate && snapshot.title.lowercased().contains("[security]")
    }
}
