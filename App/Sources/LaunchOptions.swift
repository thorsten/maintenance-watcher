import Foundation
import GitHubAdapter
import MaintenanceCore

/// What the launch arguments ask for.
struct LaunchOptions: Equatable {
    /// Starts the app with the mock adapter instead of a hosting platform.
    static let mockArgument = "--mock"

    let useMock: Bool

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        useMock = arguments.contains(Self.mockArgument)
    }

    func makeAdapter() -> any PlatformAdapter {
        useMock ? MockAdapter() : GitHubAdapter()
    }
}
