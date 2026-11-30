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
        #expect(!options.isRunningTests)
        #expect((options.makeAdapter() as? GitHubAdapter)?.host == "github.com")
    }

    @Test("the app knows when it is only the host of its tests")
    func testHost() {
        let options = LaunchOptions(arguments: ["/path/to/app"], environment: ["XCTestConfigurationFilePath": "/x"])

        #expect(options.isRunningTests)
        // This very test run is hosted by the app: the real environment must say so too.
        #expect(LaunchOptions().isRunningTests)
    }
}
