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

    @Test("every CI status has its own symbol and label, so colour is never the only signal")
    func ciStatusIsDistinguishable() {
        #expect(Set(CIStatus.allCases.map(\.symbolName)).count == CIStatus.allCases.count)
        #expect(Set(CIStatus.allCases.map(\.label)).count == CIStatus.allCases.count)
    }
}
