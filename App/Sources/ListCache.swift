import Foundation
import MaintenanceCore

/// The last known list, kept between launches so the popover is never empty while the first refresh runs
/// or the network is down (F11). It holds pull request metadata only: no bodies, no token.
struct CachedList: Codable, Equatable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var savedAt: Date
    var pullRequests: [UpdatePullRequest]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case savedAt = "saved_at"
        case pullRequests = "pull_requests"
    }
}

protocol ListCaching: Sendable {
    func load() -> CachedList?
    func save(_ pullRequests: [UpdatePullRequest], at date: Date)
}

/// No cache at all: previews and tests that do not care.
struct NoListCache: ListCaching {
    func load() -> CachedList? { nil }
    func save(_ pullRequests: [UpdatePullRequest], at date: Date) {}
}

/// The cache as one JSON file in the app's own Caches directory.
struct FileListCache: ListCaching {
    let fileURL: URL

    /// `~/Library/Caches/<bundle identifier>/pull-requests.json`
    static func standard(bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "info.rinne.maintenance-watcher")
        -> FileListCache?
    {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = caches.appendingPathComponent(bundleIdentifier, isDirectory: true)
        return FileListCache(fileURL: directory.appendingPathComponent("pull-requests.json"))
    }

    /// A corrupt cache is discarded and rebuilt. A cache written by a newer version is left untouched.
    func load() -> CachedList? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        if isFromNewerVersion(data) { return nil }
        guard let cached = try? FileListCache.decoder.decode(CachedList.self, from: data),
            cached.schemaVersion == CachedList.currentSchemaVersion
        else {
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
        return cached
    }

    func save(_ pullRequests: [UpdatePullRequest], at date: Date) {
        if let existing = try? Data(contentsOf: fileURL), isFromNewerVersion(existing) { return }
        let cached = CachedList(
            schemaVersion: CachedList.currentSchemaVersion, savedAt: date, pullRequests: pullRequests
        )
        guard let data = try? FileListCache.encoder.encode(cached) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? data.write(to: fileURL, options: .atomic)
    }

    private struct Version: Decodable {
        var schemaVersion: Int

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
        }
    }

    private func isFromNewerVersion(_ data: Data) -> Bool {
        guard let version = try? JSONDecoder().decode(Version.self, from: data) else { return false }
        return version.schemaVersion > CachedList.currentSchemaVersion
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
