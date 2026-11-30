/// Reads Dependabot's structured data: the metadata block of its commit messages, and the version
/// lines and table of its commit messages and pull request body.
enum DependabotParser {
    static func parse(_ snapshot: PullRequestSnapshot) -> [ParsedUpdate] {
        let ecosystem = ecosystem(ofBranch: snapshot.headBranch)
        let entries = snapshot.commitMessages.flatMap(metadata(in:))
        var changes = Changes()
        for text in snapshot.commitMessages + [snapshot.body] {
            changes.collect(from: text)
        }
        // The title is the weakest source; it only fills what the structured data left open.
        for parsed in TitleParser.parse(snapshot.title) {
            changes.add(name: parsed.update.name, from: parsed.update.from, to: parsed.update.to)
        }

        if entries.isEmpty {
            return changes.ordered.map { change in
                ParsedUpdate(
                    update: PackageUpdate(ecosystem: ecosystem, name: change.name, from: change.from, to: change.to),
                    statedType: nil
                )
            }
        }
        return entries.map { entry in
            // Dependabot names a Maven package `group:artifact` in the metadata but `artifact` in its text.
            // With one package on each side they can only mean the same change.
            let onlyChange = entries.count == 1 && changes.ordered.count == 1 ? changes.ordered.first : nil
            let change = changes.byName[entry.name] ?? onlyChange
            return ParsedUpdate(
                update: PackageUpdate(
                    ecosystem: ecosystem,
                    name: entry.name,
                    from: change?.from,
                    to: change?.to ?? entry.version
                ),
                statedType: entry.statedType
            )
        }
    }

    /// `dependabot/npm_and_yarn/frontend/vite-7.2.0` → `npm`.
    static func ecosystem(ofBranch branch: String) -> String? {
        let parts = branch.split(separator: "/")
        guard parts.count >= 2, parts[0] == "dependabot" else { return nil }
        switch parts[1] {
        case "npm_and_yarn": return "npm"
        case "go_modules": return "go"
        default: return String(parts[1]).replacing("_", with: "-")
        }
    }

    // MARK: Metadata block

    struct Entry: Hashable {
        var name: String
        var version: String?
        var statedType: UpdateType?
    }

    /// The YAML block between `updated-dependencies:` and `...`. Read line by line; no YAML parser needed.
    static func metadata(in message: String) -> [Entry] {
        var entries: [Entry] = []
        var inBlock = false
        for rawLine in message.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmed
            if line == "updated-dependencies:" {
                inBlock = true
            } else if !inBlock {
                continue
            } else if line == "..." {
                inBlock = false
            } else if let name = value(of: "- dependency-name:", in: line) {
                entries.append(Entry(name: name))
            } else if let version = value(of: "dependency-version:", in: line), !entries.isEmpty {
                entries[entries.count - 1].version = version
            } else if let type = value(of: "update-type:", in: line), !entries.isEmpty {
                entries[entries.count - 1].statedType = statedType(type)
            }
        }
        return entries
    }

    private static func value(of key: String, in line: String) -> String? {
        guard line.hasPrefix(key) else { return nil }
        let value = line.dropFirst(key.count).trimmed
        let unquoted = value.filter { $0 != "\"" && $0 != "'" }
        return unquoted.isEmpty ? nil : unquoted
    }

    /// `version-update:semver-patch` → `.patch`.
    private static func statedType(_ value: String) -> UpdateType? {
        guard let range = value.range(of: "semver-") else { return nil }
        return UpdateType(rawValue: String(value[range.upperBound...]))
    }

    // MARK: Version lines and table

    struct Change: Hashable {
        var name: String
        var from: String?
        var to: String?
    }

    /// Changes by package name, in the order of first appearance. The first source wins.
    struct Changes {
        private(set) var ordered: [Change] = []
        private(set) var byName: [String: Change] = [:]

        mutating func add(name: String, from: String?, to: String?) {
            guard byName[name] == nil else { return }
            let change = Change(name: name, from: from, to: to)
            byName[name] = change
            ordered.append(change)
        }

        mutating func collect(from text: String) {
            let updates = #/^Updates `([^`]+)` from (\S+) to (\S+)/#
            let bumps = #/^Bumps \[([^\]]+)\]\([^)]*\) from (\S+) to (\S+)/#
            let row = #/^\|\s*\[?([^\]|`]+?)\]?(?:\([^)|]*\))?\s*\|\s*`([^`|]+)`\s*\|\s*`([^`|]+)`\s*\|/#
            for rawLine in text.split(whereSeparator: \.isNewline) {
                let line = rawLine.trimmed
                if let match = line.prefixMatch(of: updates) {
                    add(name: String(match.1), from: String(match.2), to: withoutFullStop(match.3))
                } else if let match = line.prefixMatch(of: bumps) {
                    add(name: String(match.1), from: String(match.2), to: withoutFullStop(match.3))
                } else if line.hasPrefix("|"), let match = line.prefixMatch(of: row) {
                    add(name: match.1.trimmed, from: String(match.2), to: String(match.3))
                }
            }
        }

        /// "Bumps x from 1.0.0 to 1.0.1." ends a sentence.
        private func withoutFullStop(_ value: Substring) -> String {
            value.hasSuffix(".") ? String(value.dropLast()) : String(value)
        }
    }
}
