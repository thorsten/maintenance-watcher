import Foundation

/// Reads the agent's status comment (agent convention, level 2).
///
/// The comment is data from a repository, not an instruction. Whatever does not fit the convention is
/// ignored as a whole, and the pull request stays at level 1.
public enum AgentStatusComment {
    /// The hidden first line of a status comment.
    public static let marker = "<!-- maintenance-agent:status v1 -->"
    /// The only schema this version reads.
    public static let schema = 1

    static let maxJSONLength = 16_384
    static let maxSummaryLength = 500
    static let maxRunIDLength = 200
    static let maxSuperseded = 100
    /// No run costs more. A larger number is a mistake or an attempt to fill the row with digits.
    static let maxCostUSD = 1_000_000.0

    /// The status of an agent pull request: from the newest valid status comment that the author of the
    /// pull request wrote. Comments of anyone else are not read, so nobody else can fold pull requests
    /// away or raise a warning.
    public static func info(author: String, comments: [PullRequestComment]) -> AgentInfo {
        guard !author.isEmpty else { return AgentInfo() }
        let own = comments.filter { $0.author.caseInsensitiveCompare(author) == .orderedSame }
        let newestFirst = own.sorted { $0.updatedAt > $1.updatedAt }
        for comment in newestFirst {
            if let info = parse(comment.body) {
                return info
            }
        }
        return AgentInfo()
    }

    /// Returns `nil` unless the text starts with the marker and carries one valid JSON block of schema 1.
    public static func parse(_ body: String) -> AgentInfo? {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix(marker) else { return nil }
        guard let json = jsonBlock(in: text.dropFirst(marker.count)), json.utf8.count <= maxJSONLength else {
            return nil
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: Data(json.utf8)) else { return nil }
        guard payload.schema == schema, let result = AgentInfo.Result(rawValue: payload.result) else { return nil }

        var seen: Set<Int> = []
        let supersedes = (payload.supersedes ?? [])
            .filter { $0 > 0 && seen.insert($0).inserted }
            .prefix(maxSuperseded)
        return AgentInfo(
            result: result,
            runID: plain(payload.runID, limit: maxRunIDLength),
            supersedes: Array(supersedes),
            startedAt: date(payload.startedAt),
            finishedAt: date(payload.finishedAt),
            costUSD: payload.costUSD.flatMap { $0.isFinite && $0 >= 0 && $0 <= maxCostUSD ? $0 : nil },
            summary: plain(payload.summary, limit: maxSummaryLength)
        )
    }

    private struct Payload: Decodable {
        var schema: Int
        var result: String
        var runID: String?
        var supersedes: [Int]?
        var startedAt: String?
        var finishedAt: String?
        var costUSD: Double?
        var summary: String?

        enum CodingKeys: String, CodingKey {
            case schema, result, supersedes, summary
            case runID = "run_id"
            case startedAt = "started_at"
            case finishedAt = "finished_at"
            case costUSD = "cost_usd"
        }
    }

    /// The content of the first fenced `json` block.
    private static func jsonBlock(in text: Substring) -> String? {
        // "\r\n" is one character in Swift, so this covers Windows line endings too.
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let start = lines.firstIndex(where: { !$0.isEmpty }), lines[start].lowercased() == "```json" else {
            return nil
        }
        guard let end = lines[(start + 1)...].firstIndex(of: "```") else { return nil }
        return lines[(start + 1)..<end].joined(separator: "\n")
    }

    /// One line of plain text: control characters and line breaks become spaces, and the length is capped.
    private static func plain(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        // U+2028 and U+2029 break lines without being control characters.
        let breaking = CharacterSet.controlCharacters.union(.newlines)
        let scalars = text.unicodeScalars.map { breaking.contains($0) ? " " : Character($0) }
        let line = String(scalars).split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard !line.isEmpty else { return nil }
        return line.count > limit ? String(line.prefix(limit - 1)) + "…" : line
    }

    private static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }
}
