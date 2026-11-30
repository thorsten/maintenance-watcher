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

    /// Every failure is `.auth`: `gh` is missing, not logged in for this host, or printed nothing.
    func token(host: String) async throws -> String {
        guard let executableURL, GitHubCLI.isValidHost(host) else { throw AdapterError.auth }
        let output = try await GitHubCLI.run(executableURL, arguments: ["auth", "token", "--hostname", host])
        let token = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw AdapterError.auth }
        return token
    }

    /// The host becomes a command-line argument, so it must look like a host and never like an option.
    static func isValidHost(_ host: String) -> Bool {
        guard let first = host.first, first.isLetter || first.isNumber else { return false }
        return host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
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
