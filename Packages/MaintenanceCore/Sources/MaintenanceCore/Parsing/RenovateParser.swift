/// Reads the table of Renovate's pull request body: one row per package with a "Change" column.
enum RenovateParser {
    static func parse(_ snapshot: PullRequestSnapshot) -> [ParsedUpdate] {
        var updates: [ParsedUpdate] = []
        var columns: Columns?
        for rawLine in snapshot.body.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmed
            guard line.hasPrefix("|") else {
                columns = nil
                continue
            }
            let cells = cells(of: line)
            if let header = Columns(header: cells) {
                columns = header
            } else if let columns, !isSeparator(cells), let update = update(from: cells, columns: columns) {
                updates.append(update)
            }
        }
        return updates
    }

    /// Where the columns of interest are. Renovate's column set varies with its configuration.
    private struct Columns {
        var package: Int
        var change: Int
        var update: Int?

        init?(header cells: [String]) {
            let names = cells.map { RenovateParser.linkText($0).lowercased() }
            guard let package = names.firstIndex(of: "package"), let change = names.firstIndex(of: "change") else {
                return nil
            }
            self.package = package
            self.change = change
            self.update = names.firstIndex(of: "update")
        }
    }

    private static func update(from cells: [String], columns: Columns) -> ParsedUpdate? {
        guard cells.indices.contains(columns.package), cells.indices.contains(columns.change) else { return nil }
        let name = linkText(cells[columns.package]).filter { $0 != "`" }
        let versions = cells[columns.change].matches(of: #/`([^`]+)`/#).map { String($0.1) }
        guard !name.isEmpty, let to = versions.last else { return nil }
        let stated = columns.update.flatMap {
            cells.indices.contains($0) ? UpdateType(rawValue: cells[$0].lowercased()) : nil
        }
        return ParsedUpdate(
            update: PackageUpdate(
                ecosystem: datasource(in: cells),
                name: name,
                from: versions.count > 1 ? versions.first : nil,
                to: to
            ),
            statedType: stated
        )
    }

    private static func cells(of line: String) -> [String] {
        var parts = line.split(separator: "|", omittingEmptySubsequences: false).map(\.trimmed)
        if parts.first?.isEmpty == true { parts.removeFirst() }
        if parts.last?.isEmpty == true { parts.removeLast() }
        return parts
    }

    private static func isSeparator(_ cells: [String]) -> Bool {
        cells.allSatisfy { cell in !cell.isEmpty && cell.allSatisfy { $0 == "-" || $0 == ":" } }
    }

    /// `[etag](https://…) ([source](https://…))` → `etag`; plain text stays as it is.
    private static func linkText(_ cell: String) -> String {
        if let match = cell.prefixMatch(of: #/\[([^\]]+)\]\(/#) {
            return String(match.1)
        }
        if let end = cell.range(of: " (") {
            return cell[..<end.lowerBound].trimmed
        }
        return cell
    }

    /// Renovate's diff and badge links name the datasource: `renovatebot.com/diffs/npm/…`.
    private static func datasource(in cells: [String]) -> String? {
        for cell in cells {
            if let match = cell.firstMatch(of: #/(?:\/diffs\/|\/badges\/age\/)([a-z0-9-]+)\//#) {
                return String(match.1)
            }
        }
        return nil
    }
}
