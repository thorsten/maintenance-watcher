import GitHubAdapter
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("Launch options")
struct LaunchOptionsTests {
    @Test("--mock selects the mock adapter")
    func mockArgument() {
        let options = LaunchOptions(arguments: ["/path/to/app", "--mock"])

        #expect(options.useMock)
        #expect(options.makeAdapter() is MockAdapter)
    }

    @Test("without --mock the GitHub adapter is used")
    func defaultIsLive() {
        let options = LaunchOptions(arguments: ["/path/to/app"])

        #expect(!options.useMock)
        #expect(options.makeAdapter() is GitHubAdapter)
    }
}
