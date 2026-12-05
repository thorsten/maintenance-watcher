import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("Log file")
struct FileLoggerTests {
    private let fileURL: URL
    private let clock: @Sendable () -> Date = { Date(timeIntervalSince1970: 1_796_000_000) }

    init() {
        fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("maintenance-watcher-logs-\(UUID().uuidString)/maintenance-watcher.log")
    }

    private func text(_ url: URL? = nil) -> String {
        (try? String(contentsOf: url ?? fileURL, encoding: .utf8)) ?? ""
    }

    @Test("writes one line per event, with time and level")
    func writes() {
        let logger = FileLogger(fileURL: fileURL, now: clock)

        logger.log(.refreshFinished(updates: 145, counter: 140, seconds: 9.84))
        logger.log(.refreshFailed(account: 2, .network))

        #expect(
            text() == """
                2026-11-30T00:53:20Z info refresh finished updates=145 counter=140 seconds=9.8
                2026-11-30T00:53:20Z error refresh failed account=2 error=network

                """)
    }

    @Test("the level decides what is written")
    func levels() {
        let logger = FileLogger(fileURL: fileURL, level: .error, now: clock)
        logger.log(.refreshStarted)
        logger.log(.settingsSaved)
        logger.log(.refreshFailed(account: 1, .auth))
        #expect(text().split(separator: "\n").count == 1)

        logger.level = .debug
        logger.log(.refreshStarted)
        logger.log(.settingsSaved)
        #expect(text().split(separator: "\n").count == 3)
    }

    @Test("an error is logged by its kind only, never with the server's message")
    func errorKindOnly() {
        let logger = FileLogger(fileURL: fileURL, now: clock)

        logger.log(.refreshFailed(account: 1, .unexpected("Resource acme/secret-project protected by SAML")))
        logger.log(.refreshFailed(account: 1, .rateLimited(resetAt: nil)))

        #expect(!text().contains("secret-project"))
        #expect(text().contains("error=unexpected"))
        #expect(text().contains("error=rate-limited"))
    }

    @Test("rotates when the file is full and keeps two old files")
    func rotates() {
        let logger = FileLogger(fileURL: fileURL, maxBytes: 200, keptFiles: 2, now: clock)

        for count in 1...40 {
            logger.log(.notificationsPosted(count))
        }

        let manager = FileManager.default
        #expect(manager.fileExists(atPath: fileURL.path))
        #expect(manager.fileExists(atPath: logger.rotated(1).path))
        #expect(manager.fileExists(atPath: logger.rotated(2).path))
        #expect(!manager.fileExists(atPath: logger.rotated(3).path))
        #expect(text().utf8.count <= 200)
        // The newest line is in the current file, older ones in the rotated files.
        #expect(text().contains("count=40"))
        #expect(!text().contains("count=1\n"))
        #expect(text(logger.rotated(1)).utf8.count <= 200)
    }

    @Test("every event has a fixed text without line breaks")
    func events() {
        let events: [LogEvent] = [
            .started(version: "0.4.0", mock: false), .refreshStarted,
            .refreshFinished(updates: 1, counter: 1, seconds: 1), .refreshFailed(account: 1, .auth),
            .rateLimitLow(account: 1, remaining: 10),
            .notificationsPosted(2), .settingsProblem(.unreadable), .settingsProblem(.newerVersion(4)), .settingsSaved,
            .diagnosticsRun, .settingsEntriesIgnored(2),
        ]

        #expect(events.allSatisfy { !$0.message.isEmpty && !$0.message.contains("\n") })
        #expect(Set(events.map(\.message)).count == events.count)
    }

    @Test("the standard location is the app's Logs directory")
    func standardLocation() throws {
        let url = try #require(FileLogger.standardURL(bundleIdentifier: "info.rinne.maintenance-watcher"))

        #expect(url.path.hasSuffix("/Library/Logs/info.rinne.maintenance-watcher/maintenance-watcher.log"))
    }
}
