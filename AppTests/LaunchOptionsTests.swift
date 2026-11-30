import GitHubAdapter
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("Launch options")
struct LaunchOptionsTests {
    @Test("--mock selects the mock adapter")
    func mockArgument() {
        let options = LaunchOptions(arguments: ["/path/to/app", "--mock"], environment: [:])

        #expect(options.useMock)
        #expect(options.makeAdapter() is MockAdapter)
    }

    @Test("without --mock the GitHub adapter is used")
    func defaultIsLive() {
        let options = LaunchOptions(arguments: ["/path/to/app"], environment: [:])

        #expect(!options.useMock)
        #expect(options.refreshesAtLaunch)
        #expect((options.makeAdapter() as? GitHubAdapter)?.host == "github.com")
    }

    @Test("as a test host the app does not refresh on its own")
    func testHost() {
        let options = LaunchOptions(arguments: ["/path/to/app"], environment: ["XCTestConfigurationFilePath": "/x"])

        #expect(options.isRunningTests)
        #expect(!options.refreshesAtLaunch)
        // This very test run is hosted by the app: the real environment must say so too.
        #expect(LaunchOptions().isRunningTests)
    }
}
