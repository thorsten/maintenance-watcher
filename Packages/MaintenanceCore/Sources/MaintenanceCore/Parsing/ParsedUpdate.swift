/// One package change as a parser found it, with the update type the bot stated, if any.
struct ParsedUpdate: Hashable {
    var update: PackageUpdate
    /// Dependabot's `update-type` or Renovate's "Update" column. Only used when the versions decide nothing.
    var statedType: UpdateType?

    var updateType: UpdateType {
        let computed = VersionComparison.updateType(from: update.from, to: update.to)
        return computed == .unknown ? (statedType ?? .unknown) : computed
    }
}

/// Reads package names and versions out of a pull request.
///
/// Parsing never fails: when nothing can be read the result is empty and the pull request is shown
/// with its title and `unknown` values.
enum UpdateParser {
    static func parse(_ snapshot: PullRequestSnapshot, origin: Origin) -> [ParsedUpdate] {
        let structured: [ParsedUpdate]
        switch origin {
        case .dependabot:
            structured = DependabotParser.parse(snapshot)
        case .renovate:
            structured = RenovateParser.parse(snapshot)
        case .agent, .unknown:
            // No format is guaranteed here; try what the bots write, in case the body follows one of them.
            let dependabot = DependabotParser.parse(snapshot)
            structured = dependabot.isEmpty ? RenovateParser.parse(snapshot) : dependabot
        }
        return unique(structured.isEmpty ? TitleParser.parse(snapshot.title) : structured)
    }

    /// Monorepo updates list the same change once per directory.
    private static func unique(_ updates: [ParsedUpdate]) -> [ParsedUpdate] {
        var seen: Set<PackageUpdate> = []
        return updates.filter { seen.insert($0.update).inserted }
    }
}

extension StringProtocol {
    var trimmed: String {
        String(drop { $0.isWhitespace }.reversed().drop { $0.isWhitespace }.reversed())
    }
}
