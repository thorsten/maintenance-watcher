import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("List cache")
struct ListCacheTests {
    private let cache: FileListCache
    private let list = MockData.pullRequests(now: testNow)

    init() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("maintenance-watcher-tests-\(UUID().uuidString)")
        cache = FileListCache(fileURL: directory.appendingPathComponent("nested/pull-requests.json"))
    }

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(
            at: cache.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try text.write(to: cache.fileURL, atomically: true, encoding: .utf8)
    }

    @Test("nothing is cached before the first save")
    func emptyAtFirst() {
        #expect(cache.load() == nil)
    }

    @Test("a saved list comes back unchanged, with its time")
    func roundTrip() throws {
        cache.save(list, at: testNow)

        let cached = try #require(cache.load())
        #expect(cached.pullRequests == list)
        #expect(cached.savedAt == testNow)
        #expect(cached.schemaVersion == 1)
    }

    @Test("the file carries a schema_version")
    func schemaVersion() throws {
        cache.save(list, at: testNow)

        let text = try String(contentsOf: cache.fileURL, encoding: .utf8)
        #expect(text.contains("\"schema_version\":1"))
        #expect(text.contains("\"saved_at\""))
    }

    @Test("a corrupt cache is discarded and rebuilt", arguments: ["", "{", "not json", #"{"schema_version":1}"#, "[]"])
    func corrupt(_ content: String) throws {
        try write(content)

        #expect(cache.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: cache.fileURL.path))

        cache.save(list, at: testNow)
        #expect(cache.load()?.pullRequests == list)
    }

    @Test("a cache from a newer version is left untouched, never overwritten")
    func newerVersion() throws {
        let newer = #"{"schema_version":2,"saved_at":"2027-01-01T00:00:00Z","entries":[]}"#
        try write(newer)

        #expect(cache.load() == nil)
        cache.save(list, at: testNow)

        #expect(try String(contentsOf: cache.fileURL, encoding: .utf8) == newer)
    }

    @Test("an older schema version is discarded")
    func olderVersion() throws {
        try write(#"{"schema_version":0,"saved_at":"2026-01-01T00:00:00Z","pull_requests":[]}"#)

        #expect(cache.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: cache.fileURL.path))
    }

    @Test("the standard location is the app's own Caches directory")
    func standardLocation() throws {
        let url = try #require(FileListCache.standard(bundleIdentifier: "info.rinne.maintenance-watcher")).fileURL

        #expect(url.path.hasSuffix("/Library/Caches/info.rinne.maintenance-watcher/pull-requests.json"))
    }
}
