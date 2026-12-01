import Foundation
import MaintenanceCore
import Testing

@Suite("Agent status comment")
struct AgentStatusCommentTests {
    /// The example of `docs/AGENT-CONVENTION.md`.
    static let example = """
        <!-- maintenance-agent:status v1 -->
        ```json
        {
          "schema": 1,
          "run_id": "2026-11-30T06:00:12Z-phpmyfaq",
          "result": "ready",
          "supersedes": [1234, 1236],
          "started_at": "2026-11-30T06:00:12Z",
          "finished_at": "2026-11-30T06:07:40Z",
          "cost_usd": 0.42,
          "summary": "Merged two Dependabot updates, fixed one test."
        }
        ```
        """

    static func body(_ json: String) -> String {
        "\(AgentStatusComment.marker)\n```json\n\(json)\n```"
    }

    @Test("reads the example of the convention")
    func readsTheExample() throws {
        let info = try #require(AgentStatusComment.parse(Self.example))

        #expect(info.result == .ready)
        #expect(info.runID == "2026-11-30T06:00:12Z-phpmyfaq")
        #expect(info.supersedes == [1234, 1236])
        #expect(info.duration == 448)
        #expect(info.costUSD == 0.42)
        #expect(info.summary == "Merged two Dependabot updates, fixed one test.")
        #expect(!info.isWarning)
    }

    @Test("only schema and result are required", arguments: ["ready", "needs-attention", "failed"])
    func minimal(result: String) throws {
        let info = try #require(AgentStatusComment.parse(Self.body(#"{"schema": 1, "result": "\#(result)"}"#)))

        #expect(info.result?.rawValue == result)
        #expect(info.isWarning == (result != "ready"))
        #expect(info.supersedes.isEmpty)
        #expect(info.runID == nil)
        #expect(info.summary == nil)
        #expect(info.costUSD == nil)
        #expect(info.duration == nil)
    }

    @Test("Windows line endings and text after the block do not matter")
    func tolerant() {
        let body = "\r\n" + Self.example.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n\r\nSee the run log."

        #expect(AgentStatusComment.parse(body)?.result == .ready)
    }

    @Test(
        "anything that does not fit the convention is ignored as a whole",
        arguments: [
            // No marker, or not at the start.
            "```json\n{\"schema\": 1, \"result\": \"ready\"}\n```",
            "Status:\n<!-- maintenance-agent:status v1 -->\n```json\n{\"schema\": 1, \"result\": \"ready\"}\n```",
            // Another version of the marker.
            "<!-- maintenance-agent:status v2 -->\n```json\n{\"schema\": 1, \"result\": \"ready\"}\n```",
            // No JSON block, a block of another kind, a block that never ends.
            "<!-- maintenance-agent:status v1 -->\n{\"schema\": 1, \"result\": \"ready\"}",
            "<!-- maintenance-agent:status v1 -->\n```yaml\nschema: 1\n```",
            "<!-- maintenance-agent:status v1 -->\n```json\n{\"schema\": 1, \"result\": \"ready\"}",
            // Text between the marker and the block.
            "<!-- maintenance-agent:status v1 -->\nHello\n```json\n{\"schema\": 1, \"result\": \"ready\"}\n```",
            // Invalid JSON, an unknown schema, an unknown or missing result, a field of the wrong type.
            body("{\"schema\": 1, \"result\": "),
            body("{\"schema\": 2, \"result\": \"ready\"}"),
            body("{\"schema\": 1, \"result\": \"merged\"}"),
            body("{\"schema\": 1}"),
            body("{\"schema\": \"1\", \"result\": \"ready\"}"),
            body("{\"schema\": 1, \"result\": \"ready\", \"supersedes\": \"all\"}"),
            body("[1, 2, 3]"),
        ])
    func ignored(body: String) {
        #expect(AgentStatusComment.parse(body) == nil)
    }

    @Test("the summary becomes one line of plain text with a capped length")
    func summaryIsPlainText() throws {
        let long = String(repeating: "x", count: 2000)
        let json = #"{"schema": 1, "result": "ready", "summary": "  First line\n\n<b>second</b>\u0007\tline \#(long)"}"#
        let summary = try #require(AgentStatusComment.parse(Self.body(json))?.summary)

        #expect(summary.hasPrefix("First line <b>second</b> line xxx"))
        #expect(summary.count == 500)
        #expect(summary.hasSuffix("…"))
        #expect(!summary.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) })
    }

    @Test("an empty summary is no summary")
    func emptySummary() {
        #expect(
            AgentStatusComment.parse(Self.body(#"{"schema": 1, "result": "ready", "summary": " \n "}"#))?.summary
                == nil)
    }

    @Test("numbers of replaced pull requests are positive, unique and capped")
    func supersedes() throws {
        let many = (1...300).map(String.init).joined(separator: ", ")
        let json = #"{"schema": 1, "result": "ready", "supersedes": [7, 0, -3, 7, 9, \#(many)]}"#
        let info = try #require(AgentStatusComment.parse(Self.body(json)))

        #expect(info.supersedes.prefix(4) == [7, 9, 1, 2])
        #expect(info.supersedes.count == 100)
    }

    @Test("a cost that is not a sensible amount, and times that are no times, are left out")
    func oddValues() throws {
        let json = """
            {"schema": 1, "result": "failed", "cost_usd": -1,
             "started_at": "yesterday", "finished_at": "2026-11-30T06:07:40.250Z"}
            """
        let info = try #require(AgentStatusComment.parse(Self.body(json)))

        #expect(info.result == .failed)
        #expect(info.costUSD == nil)
        #expect(info.startedAt == nil)
        #expect(info.finishedAt != nil)
        #expect(info.duration == nil)
    }

    @Test("a run that ends before it starts has no duration")
    func backwardsRun() throws {
        let json = """
            {"schema": 1, "result": "ready",
             "started_at": "2026-11-30T07:00:00Z", "finished_at": "2026-11-30T06:00:00Z"}
            """

        #expect(try #require(AgentStatusComment.parse(Self.body(json))).duration == nil)
    }

    @Test("a block that is too large is ignored")
    func tooLarge() {
        let json = #"{"schema": 1, "result": "ready", "summary": "\#(String(repeating: "x", count: 20_000))"}"#

        #expect(AgentStatusComment.parse(Self.body(json)) == nil)
    }

    // MARK: Whose comment counts

    private func comment(_ author: String, _ result: String, minutesAgo: Double = 0) -> PullRequestComment {
        PullRequestComment(
            author: author,
            body: Self.body(#"{"schema": 1, "result": "\#(result)"}"#),
            updatedAt: Fixtures.now.addingTimeInterval(-minutesAgo * 60)
        )
    }

    @Test("only a comment of the pull request's author counts")
    func onlyTheAuthor() {
        let comments = [comment("mallory", "failed"), comment("maintenance-bot", "ready", minutesAgo: 30)]

        #expect(AgentStatusComment.info(author: "maintenance-bot", comments: comments).result == .ready)
        #expect(AgentStatusComment.info(author: "Maintenance-Bot", comments: comments).result == .ready)
        #expect(AgentStatusComment.info(author: "someone-else", comments: comments) == AgentInfo())
    }

    @Test("a pull request without a known author has no status")
    func noAuthor() {
        #expect(AgentStatusComment.info(author: "", comments: [comment("", "failed")]) == AgentInfo())
    }

    @Test("of several status comments the one changed last counts")
    func newestWins() {
        let comments = [
            comment("maintenance-bot", "failed", minutesAgo: 90),
            comment("maintenance-bot", "ready", minutesAgo: 5),
            comment("maintenance-bot", "needs-attention", minutesAgo: 60),
        ]

        #expect(AgentStatusComment.info(author: "maintenance-bot", comments: comments).result == .ready)
    }

    @Test("an invalid newer comment does not hide a valid older one")
    func invalidNewerComment() {
        let broken = PullRequestComment(
            author: "maintenance-bot", body: AgentStatusComment.marker + "\n```json\n{\n```", updatedAt: Fixtures.now)
        let comments = [comment("maintenance-bot", "needs-attention", minutesAgo: 10), broken]

        #expect(AgentStatusComment.info(author: "maintenance-bot", comments: comments).result == .needsAttention)
    }

    @Test("ordinary comments leave the pull request at level 1")
    func ordinaryComments() {
        let comments = [PullRequestComment(author: "maintenance-bot", body: "Rebased.", updatedAt: Fixtures.now)]

        #expect(AgentStatusComment.info(author: "maintenance-bot", comments: comments) == AgentInfo())
    }

    // MARK: Through the classifier

    @Test("the classifier reads the status of an agent pull request from its comments")
    func classified() throws {
        let snapshot = Fixtures.snapshot(
            title: "Weekly maintenance", author: "maintenance-bot", headBranch: "maintenance/weekly",
            comments: [PullRequestComment(author: "maintenance-bot", body: Self.example, updatedAt: Fixtures.now)]
        )
        let pullRequest = try #require(PullRequestClassifier.classify(snapshot))

        #expect(pullRequest.origin == .agent)
        #expect(pullRequest.agent?.result == .ready)
        #expect(pullRequest.agent?.supersedes == [1234, 1236])
    }

    @Test("a status comment on a pull request that is not the agent's changes nothing")
    func notAnAgentPullRequest() throws {
        let snapshot = Fixtures.snapshot(
            title: "Bump example from 1.0.0 to 1.0.1", author: "dependabot[bot]",
            headBranch: "dependabot/npm/example-1.0.1",
            comments: [PullRequestComment(author: "dependabot[bot]", body: Self.example, updatedAt: Fixtures.now)]
        )
        let pullRequest = try #require(PullRequestClassifier.classify(snapshot))

        #expect(pullRequest.origin == .dependabot)
        #expect(pullRequest.agent == nil)
    }

    @Test("a list cached before level 2 still decodes")
    func decodesOldCache() throws {
        let info = try JSONDecoder().decode(AgentInfo.self, from: Data(#"{"result": "ready"}"#.utf8))
        let empty = try JSONDecoder().decode(AgentInfo.self, from: Data("{}".utf8))

        #expect(info == AgentInfo(result: .ready))
        #expect(empty == AgentInfo())
    }

    @Test("the status survives the cache")
    func roundTrip() throws {
        let info = try #require(AgentStatusComment.parse(Self.example))
        let decoded = try JSONDecoder().decode(AgentInfo.self, from: JSONEncoder().encode(info))

        #expect(decoded == info)
    }

    @Test("line and paragraph separators do not break the one line of the summary or the run id")
    func separators() throws {
        let json = #"{"schema": 1, "result": "ready", "run_id": "a\u2029b", "summary": "a\u2028b\u2029c\u0085d"}"#
        let info = try #require(AgentStatusComment.parse(Self.body(json)))

        #expect(info.summary == "a b c d")
        #expect(info.runID == "a b")
    }

    @Test("a cost beyond any real run is left out", arguments: ["1e300", "1000000.01"])
    func absurdCost(cost: String) throws {
        let json = #"{"schema": 1, "result": "ready", "cost_usd": \#(cost)}"#
        let info = try #require(AgentStatusComment.parse(Self.body(json)))

        #expect(info.costUSD == nil)
        #expect(info.result == .ready)
    }

    @Test("a large but possible cost is kept")
    func largeCost() throws {
        let info = try #require(
            AgentStatusComment.parse(Self.body(#"{"schema": 1, "result": "ready", "cost_usd": 1000000}"#)))

        #expect(info.costUSD == 1_000_000)
    }
}
