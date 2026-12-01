import Foundation
import MaintenanceCore

/// The last known list of each account, kept between launches so the popover is never empty while the first
/// refresh runs or the network is down (F11). It holds pull request metadata only: no bodies, no token.
struct CachedList: Codable, Equatable {
    static let currentSchemaVersion = 2

    var schemaVersion: Int
    var accounts: [AccountID: AccountState]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case accounts
    }

    init(schemaVersion: Int, accounts: [AccountID: AccountState]) {
        self.schemaVersion = schemaVersion
        self.accounts = accounts
    }

    /// `accounts` is a JSON object keyed by the account id. A `[AccountID: AccountState]` dictionary would
    /// encode as an array, so it goes through `[String: AccountState]`.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        let byName = try container.decode([String: AccountState].self, forKey: .accounts)
        accounts = Dictionary(uniqueKeysWithValues: byName.map { (AccountID($0.key), $0.value) })
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        let byName = Dictionary(uniqueKeysWithValues: accounts.map { ($0.key.rawValue, $0.value) })
        try container.encode(byName, forKey: .accounts)
    }
}

/// The file of version 1: one list, saved before there were several accounts.
private struct CachedListV1: Decodable {
    var savedAt: Date
    var pullRequests: [UpdatePullRequest]

    enum CodingKeys: String, CodingKey {
        case savedAt = "saved_at"
        case pullRequests = "pull_requests"
    }
}

protocol ListCaching: Sendable {
    func load() -> [AccountID: AccountState]
    func save(_ states: [AccountID: AccountState])
}

/// No cache at all: previews and tests that do not care.
struct NoListCache: ListCaching {
    func load() -> [AccountID: AccountState] { [:] }
    func save(_ states: [AccountID: AccountState]) {}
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
    /// A version 1 cache is read as the list of the primary account and stays on disk until the next save.
    func load() -> [AccountID: AccountState] {
        guard let data = try? Data(contentsOf: fileURL) else { return [:] }
        let version = storedVersion(data)
        if let version, version > CachedList.currentSchemaVersion { return [:] }
        if version == 1, let old = try? FileListCache.decoder.decode(CachedListV1.self, from: data) {
            return [.primary: AccountState(pullRequests: old.pullRequests, fetchedAt: old.savedAt)]
        }
        if let cached = try? FileListCache.decoder.decode(CachedList.self, from: data),
            cached.schemaVersion == CachedList.currentSchemaVersion
        {
            return cached.accounts
        }
        try? FileManager.default.removeItem(at: fileURL)
        return [:]
    }

    func save(_ states: [AccountID: AccountState]) {
        if let existing = try? Data(contentsOf: fileURL), isFromNewerVersion(existing) { return }
        let cached = CachedList(schemaVersion: CachedList.currentSchemaVersion, accounts: states)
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

    private func storedVersion(_ data: Data) -> Int? {
        try? JSONDecoder().decode(Version.self, from: data).schemaVersion
    }

    private func isFromNewerVersion(_ data: Data) -> Bool {
        (storedVersion(data) ?? 0) > CachedList.currentSchemaVersion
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
