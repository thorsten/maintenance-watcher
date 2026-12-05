import Foundation
import MaintenanceCore

enum LogLevel: String, Codable, CaseIterable, Comparable {
    case error, info, debug

    private var rank: Int {
        switch self {
        case .error: 0
        case .info: 1
        case .debug: 2
        }
    }

    static func < (lhs: LogLevel, rhs: LogLevel) -> Bool { lhs.rank < rhs.rank }
}

/// Everything that can be logged. There is no way to log free text, so neither a token nor a pull
/// request title or body can end up in the log file.
enum LogEvent: Equatable {
    case started(version: String, mock: Bool)
    case refreshStarted
    case refreshFinished(updates: Int, counter: Int, seconds: Double)
    /// `account` is the account's 1-based position among the accounts in use (those of a platform this version
    /// knows), never its host or login. Diagnostics number their blocks the same way.
    case refreshFailed(account: Int, AdapterError)
    case rateLimitLow(account: Int, remaining: Int)
    case notificationsPosted(Int)
    case settingsProblem(SettingsStore.Problem)
    /// Entries of the account list that were left out when the file was read. Only their number.
    case settingsEntriesIgnored(Int)
    case settingsSaved
    case diagnosticsRun

    var level: LogLevel {
        switch self {
        case .refreshFailed, .settingsProblem, .settingsEntriesIgnored: .error
        case .started, .refreshFinished, .rateLimitLow, .notificationsPosted, .settingsSaved, .diagnosticsRun: .info
        case .refreshStarted: .debug
        }
    }

    var message: String {
        switch self {
        case .started(let version, let mock): "started version=\(version) mock=\(mock)"
        case .refreshStarted: "refresh started"
        case .refreshFinished(let updates, let counter, let seconds):
            "refresh finished updates=\(updates) counter=\(counter) seconds=\(String(format: "%.1f", seconds))"
        case .refreshFailed(let account, let error):
            "refresh failed account=\(account) error=\(LogEvent.name(of: error))"
        case .rateLimitLow(let account, let remaining): "rate limit low account=\(account) remaining=\(remaining)"
        case .notificationsPosted(let count): "notifications posted count=\(count)"
        case .settingsProblem(.unreadable): "settings file unreadable; not written"
        case .settingsProblem(.newerVersion(let version)): "settings file from newer version=\(version); not written"
        case .settingsEntriesIgnored(let count): "settings file has account entries left out count=\(count)"
        case .settingsSaved: "settings saved"
        case .diagnosticsRun: "diagnostics run"
        }
    }

    /// Only the kind of error. A server message could name a repository.
    static func name(of error: AdapterError) -> String {
        switch error {
        case .auth: "auth"
        case .rateLimited: "rate-limited"
        case .network: "network"
        case .unexpected: "unexpected"
        }
    }
}

protocol EventLogging: Sendable {
    func log(_ event: LogEvent)
}

struct NoLogger: EventLogging {
    func log(_ event: LogEvent) {}
}

/// A rotating log file in the app's Logs directory.
final class FileLogger: EventLogging, @unchecked Sendable {
    let fileURL: URL
    private let maxBytes: Int
    private let keptFiles: Int
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var currentLevel: LogLevel

    /// `~/Library/Logs/<bundle identifier>/maintenance-watcher.log`
    static func standardURL(bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "info.rinne.maintenance-watcher")
        -> URL?
    {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent(bundleIdentifier, isDirectory: true)
            .appendingPathComponent("maintenance-watcher.log")
    }

    init(
        fileURL: URL, level: LogLevel = .info, maxBytes: Int = 512 * 1024, keptFiles: Int = 2,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.fileURL = fileURL
        self.currentLevel = level
        self.maxBytes = maxBytes
        self.keptFiles = keptFiles
        self.now = now
    }

    var level: LogLevel {
        get { lock.withLock { currentLevel } }
        set { lock.withLock { currentLevel = newValue } }
    }

    func log(_ event: LogEvent) {
        lock.withLock {
            guard event.level <= currentLevel else { return }
            let line = "\(now().ISO8601Format()) \(event.level.rawValue) \(event.message)\n"
            let manager = FileManager.default
            try? manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            rotateIfNeeded(adding: line.utf8.count)
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data(line.utf8))
            } else {
                try? Data(line.utf8).write(to: fileURL)
            }
        }
    }

    /// `name.log` becomes `name.1.log`, that one `name.2.log`, and the oldest is removed.
    private func rotateIfNeeded(adding bytes: Int) {
        let manager = FileManager.default
        let size = (try? manager.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? 0
        guard size > 0, size + bytes > maxBytes else { return }
        try? manager.removeItem(at: rotated(keptFiles))
        for index in stride(from: keptFiles - 1, through: 1, by: -1) {
            try? manager.moveItem(at: rotated(index), to: rotated(index + 1))
        }
        if keptFiles > 0 {
            try? manager.moveItem(at: fileURL, to: rotated(1))
        } else {
            try? manager.removeItem(at: fileURL)
        }
    }

    func rotated(_ index: Int) -> URL {
        let name = fileURL.deletingPathExtension().lastPathComponent
        return fileURL.deletingLastPathComponent().appendingPathComponent("\(name).\(index).log")
    }
}
