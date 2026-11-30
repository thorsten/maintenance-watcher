/// The fallback: package and versions from the pull request title.
enum TitleParser {
    static func parse(_ title: String) -> [ParsedUpdate] {
        let subject = cleaned(title)
        return dependabotBump(subject) ?? dependabotRequirement(subject) ?? renovateUpdate(subject) ?? []
    }

    /// Removes a Conventional Commits prefix, Renovate's base branch suffix and its security marker.
    static func cleaned(_ title: String) -> String {
        var subject = title.trimmed
        if let prefix = subject.prefixMatch(of: #/[A-Za-z]+(?:\([^)]*\))?!?:\s*/#) {
            subject = String(subject[prefix.range.upperBound...])
        }
        subject = subject.replacing(#/\s*\[security\]/#.ignoresCase(), with: "")
        subject = subject.replacing(#/\s+\([A-Za-z0-9._\/-]+\)$/#, with: "")
        return subject.trimmed
    }

    /// `Bump symfony/console from 7.3.1 to 7.3.2`, optionally followed by ` in /path` or ` in the x group`.
    private static func dependabotBump(_ subject: String) -> [ParsedUpdate]? {
        let pattern = #/^bump (\S+) from (\S+) to (\S+)(?: in .+)?$/#.ignoresCase()
        guard let match = subject.wholeMatch(of: pattern) else { return nil }
        return [update(name: match.1, from: match.2, to: match.3)]
    }

    /// `Update tabulate requirement from >=0.9 to >=0.10.0`.
    private static func dependabotRequirement(_ subject: String) -> [ParsedUpdate]? {
        let pattern = #/^update (\S+) requirement from (.+?) to (.+?)(?: in \/.*)?$/#.ignoresCase()
        guard let match = subject.wholeMatch(of: pattern) else { return nil }
        return [update(name: match.1, from: match.2, to: match.3)]
    }

    /// `Update dependency vite to v8.4.0`, `Update postgres Docker tag to v17.12`,
    /// `Update node Docker digest to 3f1c9ab`.
    private static func renovateUpdate(_ subject: String) -> [ParsedUpdate]? {
        guard let match = subject.wholeMatch(of: #/^update (.+) to (\S+)$/#.ignoresCase()) else { return nil }
        var name = String(match.1)
        name = name.replacing(#/^(?:dependency|provider|tool|module|plugin|image) /#.ignoresCase(), with: "")
        name = name.replacing(
            #/ (?:docker tag|docker digest|action|digest|orb|monorepo|packages)$/#.ignoresCase(), with: "")
        guard !name.isEmpty, !name.contains(" ") else { return nil }
        return [update(name: Substring(name), from: nil, to: match.2)]
    }

    private static func update(name: Substring, from: Substring?, to: Substring) -> ParsedUpdate {
        ParsedUpdate(
            update: PackageUpdate(ecosystem: nil, name: String(name), from: from.map(String.init), to: String(to)),
            statedType: nil
        )
    }
}
