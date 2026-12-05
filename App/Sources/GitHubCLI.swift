import Foundation
import MaintenanceCore

/// Reads the token of the GitHub CLI with `gh auth token`. This is the only process the app ever starts.
///
/// The token is handed to the caller and kept nowhere: not in a property, not in a log, not in an error.
struct GitHubCLI: Sendable {
    /// An app started from Finder does not inherit the shell's `PATH`, so `gh` is looked up where
    /// Homebrew installs it.
    static let defaultLocations = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"]

    /// `gh` answers at once. One that waits, for a keychain prompt for example, is ended after this long.
    static let defaultTimeout: TimeInterval = 10

    /// Candidate paths, in order. A path from the settings comes first.
    let locations: [String]
    /// How long `gh` may take before it is ended and counts as not logged in.
    let timeout: TimeInterval

    init(
        customPath: String? = nil, locations: [String] = GitHubCLI.defaultLocations,
        timeout: TimeInterval = GitHubCLI.defaultTimeout
    ) {
        self.locations = [customPath].compactMap { $0 }.filter { !$0.isEmpty } + locations
        self.timeout = timeout
    }

    /// The first candidate that exists and is executable.
    var executableURL: URL? {
        locations.first { FileManager.default.isExecutableFile(atPath: $0) }.map(URL.init(fileURLWithPath:))
    }

    /// Every failure is `.auth`: `gh` is missing, not logged in for this host and login, or printed nothing.
    /// An empty login asks for the host's active account.
    func token(host: String, login: String = "") async throws -> String {
        guard let arguments = GitHubCLI.arguments(host: host, login: login), let executableURL else {
            throw AdapterError.auth
        }
        let output = try await GitHubCLI.run(executableURL, arguments: arguments, timeout: timeout)
        let token = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw AdapterError.auth }
        return token
    }

    /// The arguments for `gh`, or nil when host or login must not become an argument.
    static func arguments(host: String, login: String) -> [String]? {
        guard isValidHost(host) else { return nil }
        let login = login.trimmingCharacters(in: .whitespacesAndNewlines)
        if login.isEmpty { return ["auth", "token", "--hostname", host] }
        guard isValidLogin(login) else { return nil }
        return ["auth", "token", "--hostname", host, "--user", login]
    }

    /// The host becomes a command-line argument, so it must look like a host and never like an option.
    static func isValidHost(_ host: String) -> Bool {
        HostName.isValid(host)
    }

    /// The login becomes a command-line argument too. It starts with a letter or a digit and holds only
    /// letters, digits, `-` and `_` (managed accounts are named `handle_shortcode`), so it is never an option.
    static func isValidLogin(_ login: String) -> Bool {
        guard let first = login.first, login.count <= 100, first.isASCII, first.isLetter || first.isNumber else {
            return false
        }
        return login.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// Runs `gh` and returns what it printed. A `gh` that takes longer than `timeout`, or whose task is
    /// cancelled, is terminated; both count as a failure, so a refresh never waits on it for good.
    private static func run(_ executable: URL, arguments: [String], timeout: TimeInterval) async throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { finished in
                    continuation.resume(returning: finished.terminationStatus)
                }
                do {
                    try process.run()
                    // Does nothing once `gh` has ended.
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                        if process.isRunning { process.terminate() }
                    }
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: AdapterError.auth)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
        // Only a `gh` that ended by itself has closed the pipe; after a termination nothing is read.
        guard status == 0, process.terminationReason == .exit else { throw AdapterError.auth }
        // The output is a single short line, far below the pipe's buffer, so reading after exit cannot block.
        let data = output.fileHandleForReading.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else { throw AdapterError.auth }
        return text
    }
}
