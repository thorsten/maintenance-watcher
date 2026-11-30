import Foundation
import MaintenanceCore

@testable import MaintenanceWatcher

let testNow = Date(timeIntervalSince1970: 1_796_000_000)

/// Returns one scripted result per call, in order, and reports a rate limit when one is set.
actor ScriptedAdapter: PlatformAdapter, RateLimitReporting {
    nonisolated let platform: Platform = .gitHub
    private var results: [Result<[UpdatePullRequest], AdapterError>]
    private var rateLimit: RateLimitStatus?

    init(results: [Result<[UpdatePullRequest], AdapterError>], rateLimit: RateLimitStatus? = nil) {
        self.results = results
        self.rateLimit = rateLimit
    }

    func checkAuth() async throws -> AccountInfo {
        AccountInfo(login: "octocat")
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        guard !results.isEmpty else { throw AdapterError.unexpected("No scripted result left.") }
        return try results.removeFirst().get()
    }

    func rateLimitStatus() async -> RateLimitStatus? { rateLimit }
}

/// Keeps the cached list in memory and counts what happens to it.
final class MemoryCache: ListCaching, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: CachedList?
    private var saves = 0

    init(_ stored: CachedList? = nil) {
        self.stored = stored
    }

    var current: CachedList? { lock.withLock { stored } }
    var saveCount: Int { lock.withLock { saves } }

    func load() -> CachedList? { current }

    func save(_ pullRequests: [UpdatePullRequest], at date: Date) {
        lock.withLock {
            saves += 1
            stored = CachedList(
                schemaVersion: CachedList.currentSchemaVersion, savedAt: date, pullRequests: pullRequests
            )
        }
    }
}

/// Records the links that would have been opened or copied.
@MainActor
final class RecordingLinks: LinkOpening {
    private(set) var opened: [URL] = []
    private(set) var copied: [URL] = []

    func open(_ url: URL) { opened.append(url) }
    func copy(_ url: URL) { copied.append(url) }
}

extension UpdatePullRequest {
    /// The same pull request with another link, as a hostile or broken adapter might deliver it.
    func with(webURL: URL) -> UpdatePullRequest {
        UpdatePullRequest(
            id: id, repository: repository, number: number, title: title, webURL: webURL, author: author,
            createdAt: createdAt, updatedAt: updatedAt, isDraft: isDraft, origin: origin, updates: updates,
            updateType: updateType, isSecurity: isSecurity, ci: ci, review: review, mergeable: mergeable, agent: agent
        )
    }
}

/// Keeps the ledger in memory.
final class MemoryLedgerStore: LedgerStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var ledger = NotificationLedger()

    func load() -> NotificationLedger { lock.withLock { ledger } }
    func save(_ ledger: NotificationLedger) { lock.withLock { self.ledger = ledger } }
}

/// Records what would have been shown as a system notification.
@MainActor
final class RecordingNotifier: NotificationPosting {
    private(set) var posted: [NotificationContent] = []

    func post(_ notifications: [NotificationContent]) async {
        posted += notifications
    }
}

/// Records the events that would have been written to the log file.
final class RecordingLogger: EventLogging, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [LogEvent] = []

    var events: [LogEvent] { lock.withLock { recorded } }
    func log(_ event: LogEvent) { lock.withLock { recorded.append(event) } }
}
