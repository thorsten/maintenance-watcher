import Testing

@testable import MaintenanceWatcher

@Suite("Launch options")
struct LaunchOptionsTests {
    @Test("--mock selects mock mode")
    func mockArgument() {
        #expect(LaunchOptions(arguments: ["/path/to/app", "--mock"], environment: [:]).useMock)
        #expect(!LaunchOptions(arguments: ["/path/to/app"], environment: [:]).useMock)
        #expect(!LaunchOptions(arguments: ["/path/to/app"], environment: [:]).isRunningTests)
    }

    @Test("the app knows when it is only the host of its tests")
    func testHost() {
        let options = LaunchOptions(arguments: ["/path/to/app"], environment: ["XCTestConfigurationFilePath": "/x"])

        #expect(options.isRunningTests)
        // This very test run is hosted by the app: the real environment must say so too.
        #expect(LaunchOptions().isRunningTests)
    }
}
