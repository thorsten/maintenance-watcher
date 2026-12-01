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
        #expect(cache.load().isEmpty)
    }

    @Test("the lists of two accounts survive a round trip with their own times")
    func roundTrip() {
        let work = AccountID("work")
        let earlier = testNow.addingTimeInterval(-600)
        cache.save([
            .primary: AccountState(
                pullRequests: list, fetchedAt: testNow, error: .network, rateLimit: nil),
            work: AccountState(pullRequests: Array(list.prefix(2)), fetchedAt: earlier),
        ])

        let loaded = cache.load()
        #expect(loaded.count == 2)
        #expect(loaded[.primary]?.pullRequests == list)
        #expect(loaded[.primary]?.fetchedAt == testNow)
        #expect(loaded[work]?.pullRequests == Array(list.prefix(2)))
        #expect(loaded[work]?.fetchedAt == earlier)
        #expect(loaded[.primary]?.error == nil)
        #expect(loaded[.primary]?.rateLimit == nil)
    }

    @Test("a version 1 cache is read as the list of the primary account")
    func versionOne() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let json = try #require(String(data: encoder.encode(list), encoding: .utf8))
        try write(#"{"schema_version":1,"saved_at":"2026-11-30T09:14:00Z","pull_requests":\#(json)}"#)

        let loaded = cache.load()
        #expect(Array(loaded.keys) == [.primary])
        #expect(loaded[.primary]?.pullRequests == list)
        #expect(loaded[.primary]?.fetchedAt == ISO8601DateFormatter().date(from: "2026-11-30T09:14:00Z"))
        #expect(FileManager.default.fileExists(atPath: cache.fileURL.path))
    }

    @Test("the cache file holds an object keyed by account id")
    func keyedObject() throws {
        cache.save([.primary: AccountState(pullRequests: list, fetchedAt: testNow)])

        let data = try Data(contentsOf: cache.fileURL)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(root["schema_version"] as? Int == 2)
        let accounts = try #require(root["accounts"] as? [String: Any])
        #expect(Array(accounts.keys) == ["primary"])
    }

    @Test("a corrupt cache is discarded and rebuilt", arguments: ["", "{", "not json", #"{"schema_version":2}"#, "[]"])
    func corrupt(_ content: String) throws {
        try write(content)

        #expect(cache.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: cache.fileURL.path))

        cache.save([.primary: AccountState(pullRequests: list, fetchedAt: testNow)])
        #expect(cache.load()[.primary]?.pullRequests == list)
    }

    @Test("a cache from a newer version is neither read nor overwritten")
    func newerVersion() throws {
        let newer = #"{"schema_version":3,"accounts":{},"entries":[]}"#
        try write(newer)

        #expect(cache.load().isEmpty)
        cache.save([.primary: AccountState(pullRequests: list, fetchedAt: testNow)])

        #expect(try String(contentsOf: cache.fileURL, encoding: .utf8) == newer)
    }

    @Test("an older schema version is discarded")
    func olderVersion() throws {
        try write(#"{"schema_version":0,"saved_at":"2026-01-01T00:00:00Z","pull_requests":[]}"#)

        #expect(cache.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: cache.fileURL.path))
    }

    @Test("the standard location is the app's own Caches directory")
    func standardLocation() throws {
        let url = try #require(FileListCache.standard(bundleIdentifier: "info.rinne.maintenance-watcher")).fileURL

        #expect(url.path.hasSuffix("/Library/Caches/info.rinne.maintenance-watcher/pull-requests.json"))
    }
}
