import Foundation

/// What the launch arguments and the environment ask for.
struct LaunchOptions: Equatable {
    /// Starts the app with the mock adapter instead of a hosting platform.
    static let mockArgument = "--mock"

    let useMock: Bool
    /// True when the app is only the host of its unit tests.
    let isRunningTests: Bool

    init(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        useMock = arguments.contains(Self.mockArgument)
        isRunningTests = environment["XCTestConfigurationFilePath"] != nil
    }
}
