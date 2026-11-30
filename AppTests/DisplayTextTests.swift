import AppKit
import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("Display text")
struct DisplayTextTests {
    private let list = MockData.pullRequests(now: Date(timeIntervalSince1970: 1_796_000_000))

    private func summary(_ number: Int) -> String? {
        list.first { $0.number == number }?.summary
    }

    @Test("a single update shows package and version change")
    func singleUpdate() {
        #expect(summary(405) == "symfony/console 7.3.1 → 7.3.2")
    }

    @Test("a grouped update shows the number of packages")
    func groupedUpdate() {
        #expect(summary(150) == "4 packages")
    }

    @Test("an unparsed pull request falls back to its title")
    func unparsed() {
        #expect(summary(27) == "Update dependencies")
    }

    @Test("a package line shows whatever versions are known")
    func packageSummary() {
        #expect(PackageUpdate(ecosystem: nil, name: "vite", from: "7.1.0", to: "7.2.0").summary == "vite 7.1.0 → 7.2.0")
        #expect(PackageUpdate(ecosystem: nil, name: "vite", from: nil, to: "7.2.0").summary == "vite → 7.2.0")
        #expect(PackageUpdate(ecosystem: nil, name: "vite", from: nil, to: nil).summary == "vite")
    }

    static let ages: [(hours: Double, expected: String)] = [
        (0, "0m"), (0.7, "42m"), (1, "1h"), (47, "47h"), (48, "2d"), (13 * 24, "13d"), (14 * 24, "2w"),
        (8 * 7 * 24, "8w"), (90 * 24, "3mo"), (-5, "0m"),
    ]

    @Test("the age is short and readable", arguments: ages)
    func age(hours: Double, expected: String) throws {
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        // The first mock pull request is five hours older than the clock its list was built with.
        let listClock = now.addingTimeInterval((5 - hours) * 3600)
        let pullRequest = try #require(MockData.pullRequests(now: listClock).first)

        #expect(pullRequest.age(now: now) == expected)
    }

    @Test(
        "the age of the list reads naturally",
        arguments: [
            (0, "just now"), (59, "just now"), (60, "1 min ago"), (3599, "59 min ago"), (3600, "1 h ago"),
            (47 * 3600, "47 h ago"), (48 * 3600, "2 d ago"), (-30, "just now"),
        ]
    )
    func refreshAge(seconds: Int, expected: String) {
        let now = Date(timeIntervalSince1970: 1_796_000_000)

        #expect(RefreshAge.text(since: now.addingTimeInterval(TimeInterval(-seconds)), now: now) == expected)
    }

    @Test("the menu bar item: counter hidden at zero, and a label that names every state")
    func statusItemAppearance() {
        #expect(StatusItemAppearance(status: .normal, counter: 0).title.isEmpty)
        #expect(StatusItemAppearance(status: .normal, counter: 7).title == "7")
        #expect(
            StatusItemAppearance(status: .normal, counter: 7).accessibilityLabel == "Maintenance Watcher, 7 to review")
        #expect(StatusItemAppearance(status: .normal, counter: 0).accessibilityLabel == "Maintenance Watcher")

        let states: [MenuBarStatus] = [.normal, .attention, .error, .refreshing]
        let appearances = states.map { StatusItemAppearance(status: $0, counter: 3) }
        // A variant shape per state, never colour.
        #expect(Set(appearances.map(\.imageName)).count == 4)
        // Every variant exists in the app's asset catalogue.
        #expect(appearances.allSatisfy { NSImage(named: $0.imageName) != nil })
        #expect(Set(appearances.map(\.accessibilityLabel)).count == 4)
        #expect(appearances.allSatisfy { $0.title == "3" })
    }

    @Test("every CI status has its own symbol and label, so colour is never the only signal")
    func ciStatusIsDistinguishable() {
        #expect(Set(CIStatus.allCases.map(\.symbolName)).count == CIStatus.allCases.count)
        #expect(Set(CIStatus.allCases.map(\.label)).count == CIStatus.allCases.count)
    }
}
