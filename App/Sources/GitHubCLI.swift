import Foundation
import MaintenanceCore

/// Reads the token of the GitHub CLI with `gh auth token`. This is the only process the app ever starts.
///
/// The token is handed to the caller and kept nowhere: not in a property, not in a log, not in an error.
struct GitHubCLI: Sendable {
    /// An app started from Finder does not inherit the shell's `PATH`, so `gh` is looked up where
    /// Homebrew installs it.
    static let defaultLocations = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"]

    /// Candidate paths, in order. A path from the settings comes first.
    let locations: [String]

    init(customPath: String? = nil, locations: [String] = GitHubCLI.defaultLocations) {
        self.locations = [customPath].compactMap { $0 }.filter { !$0.isEmpty } + locations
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
        let output = try await GitHubCLI.run(executableURL, arguments: arguments)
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
        guard let first = host.first, first.isLetter || first.isNumber else { return false }
        return host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
    }

    /// The login becomes a command-line argument too. It starts with a letter or a digit and holds only
    /// letters, digits, `-` and `_` (managed accounts are named `handle_shortcode`), so it is never an option.
    static func isValidLogin(_ login: String) -> Bool {
        guard let first = login.first, login.count <= 100, first.isASCII, first.isLetter || first.isNumber else {
            return false
        }
        return login.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    private static func run(_ executable: URL, arguments: [String]) async throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: AdapterError.auth)
            }
        }
        // The output is a single short line, far below the pipe's buffer, so reading after exit cannot block.
        let data = output.fileHandleForReading.readDataToEndOfFile()
        guard status == 0, let text = String(data: data, encoding: .utf8) else { throw AdapterError.auth }
        return text
    }
}
