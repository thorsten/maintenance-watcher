import Foundation
import Testing

@testable import MaintenanceWatcher

@Suite("Updater configuration (F13)")
struct UpdaterTests {
    struct Case: CustomTestStringConvertible, Sendable {
        var testDescription: String
        var feed: String?
        var key: String?
        var expected: Bool
    }

    static let feed = "https://example.github.io/app/appcast.xml"
    /// 32 zero bytes in base64: the shape of a public EdDSA key, and obviously not a real one.
    static let keyShape = String(repeating: "A", count: 43) + "="

    static let cases: [Case] = [
        Case(testDescription: "https feed and a key", feed: feed, key: keyShape, expected: true),
        Case(testDescription: "empty key", feed: feed, key: "", expected: false),
        Case(testDescription: "no key", feed: feed, key: nil, expected: false),
        Case(testDescription: "key that is not base64", feed: feed, key: "not a key", expected: false),
        Case(testDescription: "key of the wrong length", feed: feed, key: "c2hvcnQ=", expected: false),
        Case(
            testDescription: "http feed", feed: "http://example.github.io/app/appcast.xml", key: keyShape,
            expected: false),
        Case(testDescription: "empty feed", feed: "", key: keyShape, expected: false),
        Case(testDescription: "nothing", feed: nil, key: nil, expected: false),
    ]

    @Test("the updater is only switched on with an https feed and a public key", arguments: cases)
    func configuration(_ testCase: Case) {
        var info: [String: Any] = [:]
        info["SUFeedURL"] = testCase.feed
        info["SUPublicEDKey"] = testCase.key

        #expect(SparkleUpdater.isConfigured(info) == testCase.expected)
    }

    @Test("this build carries the feed address, and no public key until the owner adds one")
    func bundle() {
        let info = Bundle.main.infoDictionary ?? [:]

        #expect(info["SUFeedURL"] as? String == "https://thorsten.github.io/maintenance-watcher/appcast.xml")
        #expect(info["SUEnableAutomaticChecks"] as? Bool == true)
        #expect(info["SUVerifyUpdateBeforeExtraction"] as? Bool == true)
        // Either still empty, or a real key: never a placeholder that Sparkle would try to use.
        let key = info["SUPublicEDKey"] as? String ?? ""
        #expect(key.isEmpty || SparkleUpdater.isConfigured(info))
    }
}
