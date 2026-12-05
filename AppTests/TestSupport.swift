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

    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope))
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
    private var stored: [AccountID: AccountState]
    private var saves = 0

    init(_ stored: [AccountID: AccountState] = [:]) {
        self.stored = stored
    }

    var current: [AccountID: AccountState] { lock.withLock { stored } }
    var saveCount: Int { lock.withLock { saves } }

    func load() -> [AccountID: AccountState] { current }

    func save(_ states: [AccountID: AccountState]) {
        lock.withLock {
            saves += 1
            stored = states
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

/// A token store in memory that follows the keychain's layout through `TokenLayout`. The real keychain is
/// never touched by a test.
final class MemoryTokenStore: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    /// Token by account attribute, as the keychain would hold them.
    private var items: [String: String] = [:]

    var isEmpty: Bool { lock.withLock { items.isEmpty } }

    /// Writes an entry in the layout of the single-account versions: named after the host only.
    func seedLegacy(_ token: String, host: String) {
        lock.withLock { items[host.lowercased()] = token }
    }

    /// True while the entry in the layout of the single-account versions exists.
    func hasLegacy(host: String) -> Bool {
        lock.withLock { items[host.lowercased()] != nil }
    }

    /// The entry in the current layout, without the fallback to the old one.
    func storedToken(for key: TokenKey) -> String? {
        lock.withLock { items[TokenLayout.attribute(for: key)] }
    }

    func token(for key: TokenKey) -> String? {
        if let token = storedToken(for: key) { return token }
        if let token = lock.withLock({ items.first { TokenLayout.isOtherSpelling($0.key, of: key) }?.value }) {
            add(token, for: key, retiring: { TokenLayout.belongs($0, to: key.account) })
            return token
        }
        guard let legacy = TokenLayout.legacyAttribute(for: key),
            let token = lock.withLock({ items[legacy] })
        else { return nil }
        add(token, for: key, retiring: { TokenLayout.belongs($0, to: key.account) })
        return token
    }

    func hasToken(for key: TokenKey) -> Bool {
        lock.withLock {
            items[TokenLayout.attribute(for: key)] != nil
                || items.keys.contains { TokenLayout.isOtherSpelling($0, of: key) }
                || TokenLayout.legacyAttribute(for: key).map { items[$0] != nil } == true
        }
    }

    /// When true, every save is refused, as a locked or unreachable keychain would.
    var refusesSaves: Bool {
        get { lock.withLock { refuses } }
        set { lock.withLock { refuses = newValue } }
    }
    private var refuses = false

    @discardableResult
    func save(_ token: String, for key: TokenKey) -> Bool {
        guard !refusesSaves else { return false }
        return add(token, for: key, retiring: { TokenLayout.isRemoved($0, deleting: key.account) })
    }

    @discardableResult
    private func add(_ token: String, for key: TokenKey, retiring: (String) -> Bool) -> Bool {
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        lock.withLock {
            items = items.filter { !retiring($0.key) }
            items[TokenLayout.attribute(for: key)] = token
        }
        return true
    }

    @discardableResult
    func delete(account: AccountID) -> Bool {
        lock.withLock { items = items.filter { !TokenLayout.isRemoved($0.key, deleting: account) } }
        return true
    }
}

/// An adapter whose result can be changed between calls, and which can hold a call until it is released.
/// It waits on continuations only, so a test that uses it never sleeps.
actor SwitchableAdapter: PlatformAdapter, RateLimitReporting {
    nonisolated let platform: Platform = .gitHub
    private var result: Result<[UpdatePullRequest], AdapterError>
    private var rateLimit: RateLimitStatus?
    private var holds = false
    /// How many times `listUpdatePullRequests` was called.
    private(set) var calls = 0
    private var held: [CheckedContinuation<Void, Never>] = []
    private var waitingForHold: [CheckedContinuation<Void, Never>] = []

    init(_ pullRequests: [UpdatePullRequest] = [], rateLimit: RateLimitStatus? = nil) {
        result = .success(pullRequests)
        self.rateLimit = rateLimit
    }

    func set(_ pullRequests: [UpdatePullRequest]) { result = .success(pullRequests) }
    func fail(with error: AdapterError) { result = .failure(error) }

    /// The next calls wait until `release()`.
    func hold() { holds = true }

    /// Returns once a call is waiting.
    func waitUntilHeld() async {
        guard held.isEmpty else { return }
        await withCheckedContinuation { waitingForHold.append($0) }
    }

    /// Lets every waiting call go on; later calls do not wait.
    func release() {
        holds = false
        for continuation in held { continuation.resume() }
        held = []
    }

    func checkAuth() async throws -> AccountInfo {
        AccountInfo(login: "octocat")
    }

    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope))
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] {
        calls += 1
        if holds {
            await withCheckedContinuation { continuation in
                held.append(continuation)
                for waiting in waitingForHold { waiting.resume() }
                waitingForHold = []
            }
        }
        return try result.get()
    }

    func rateLimitStatus() async -> RateLimitStatus? { rateLimit }
}

/// One configured account on GitHub with the default scope, named as the settings would name it.
func account(
    _ id: String, host: String = "github.com", login: String = "", adapter: any PlatformAdapter
) -> ConfiguredAccount {
    let settings = AppSettings.Account(id: AccountID(id), host: host, login: login)
    return ConfiguredAccount(
        id: AccountID(id), host: host, displayName: settings.displayName, identity: settings.identity,
        source: AccountSource(id: AccountID(id), adapter: adapter, scope: .default)
    )
}

extension UpdatePullRequest {
    /// The same pull request in a repository of the same name on another host.
    func moved(to host: String) -> UpdatePullRequest {
        let base = URL(string: "https://\(host)/\(repository.owner)/\(repository.name)") ?? repository.webURL
        let moved = RepositoryRef(host: host, owner: repository.owner, name: repository.name, webURL: base)
        return UpdatePullRequest(
            id: PullRequestID(platform: id.platform, repository: moved, number: number), repository: moved,
            number: number, title: title, webURL: base.appendingPathComponent("pull/\(number)"), author: author,
            createdAt: createdAt, updatedAt: updatedAt, isDraft: isDraft, origin: origin, updates: updates,
            updateType: updateType, isSecurity: isSecurity, ci: ci, review: review, mergeable: mergeable, agent: agent
        )
    }
}
