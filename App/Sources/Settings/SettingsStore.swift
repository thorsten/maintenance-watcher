import Foundation

/// Reads and writes `settings.json` in the app's Application Support directory.
///
/// The rules of the specification: the file carries a `schema_version`; an older version is migrated
/// after a backup; a newer version is left untouched and reported; a corrupt file is reported and never
/// silently reset; keys this version does not know are preserved on write.
struct SettingsStore: Sendable {
    let fileURL: URL

    /// `~/Library/Application Support/<bundle identifier>/settings.json`
    static func standard(bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "info.rinne.maintenance-watcher")
        -> SettingsStore?
    {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let directory = support.appendingPathComponent(bundleIdentifier, isDirectory: true)
        return SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
    }

    /// Why the file cannot be used. While a problem exists, nothing is written.
    enum Problem: Equatable {
        /// The file is not valid JSON, or not a JSON object.
        case unreadable
        /// The file was written by a newer version of the app.
        case newerVersion(Int)
    }

    struct Loaded: Equatable {
        var settings: AppSettings
        var problem: Problem?
    }

    /// Never fails: with a problem the result holds the defaults (or what could be read of a newer file),
    /// and the problem says why.
    func load() -> Loaded {
        guard let data = try? Data(contentsOf: fileURL) else {
            return Loaded(settings: AppSettings(), problem: nil)
        }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return Loaded(settings: AppSettings(), problem: .unreadable)
        }
        let version = object[SettingsStore.versionKey] as? Int ?? 0
        let settings = (try? JSONDecoder().decode(AppSettings.self, from: data)) ?? AppSettings()
        if version > AppSettings.currentSchemaVersion {
            return Loaded(settings: settings, problem: .newerVersion(version))
        }
        if version < AppSettings.currentSchemaVersion {
            migrate(data, from: version, settings: settings)
        }
        return Loaded(settings: settings, problem: nil)
    }

    /// Writes the settings. Returns false, and writes nothing, while the file on disk has a problem.
    @discardableResult
    func save(_ settings: AppSettings) -> Bool {
        var existing: [String: Any] = [:]
        if let data = try? Data(contentsOf: fileURL) {
            guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
            if (object[SettingsStore.versionKey] as? Int ?? 0) > AppSettings.currentSchemaVersion { return false }
            existing = object
        }
        guard let encoded = try? JSONEncoder().encode(settings),
            var known = (try? JSONSerialization.jsonObject(with: encoded)) as? [String: Any]
        else { return false }
        known[SettingsStore.versionKey] = AppSettings.currentSchemaVersion

        var merged = SettingsStore.merge(known: known, into: existing)
        SettingsStore.removeMovedKeys(from: &merged)
        guard
            let data = try? JSONSerialization.data(
                withJSONObject: merged, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            )
        else { return false }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Where the previous file is kept when a migration runs.
    func backupURL(forVersion version: Int) -> URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("settings.backup-v\(version).json")
    }

    private static let versionKey = "schema_version"

    /// Keeps a backup of the previous file, then writes it in the current schema. Decoding has already read
    /// the older layout (version 1: one `account`, the fetch keys in `scope`), and `save` drops the keys that
    /// moved, so the file holds them only in their new place.
    private func migrate(_ data: Data, from version: Int, settings: AppSettings) {
        let backup = backupURL(forVersion: version)
        guard (try? data.write(to: backup, options: .atomic)) != nil else { return }
        save(settings)
    }

    /// Keys of version 1 that live elsewhere since version 2. Without this, the merge would keep them as
    /// unknown keys.
    private static func removeMovedKeys(from object: inout [String: Any]) {
        object["account"] = nil
        guard var scope = object["scope"] as? [String: Any] else { return }
        for key in ["excluded_owners", "extra_repositories", "include_forks", "include_archived"] {
            scope[key] = nil
        }
        object["scope"] = scope
    }

    /// Known values win; whatever else the file holds stays, also inside the sections.
    static func merge(known: [String: Any], into existing: [String: Any]) -> [String: Any] {
        var result = existing
        for (key, value) in known {
            if let section = value as? [String: Any], let old = existing[key] as? [String: Any] {
                result[key] = merge(known: section, into: old)
            } else {
                result[key] = value
            }
        }
        return result
    }
}
