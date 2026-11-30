import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

/// A token store in memory. The real keychain is never touched by a test.
final class MemoryTokenStore: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [String: String] = [:]

    func token(host: String) -> String? { lock.withLock { tokens[host.lowercased()] } }

    @discardableResult
    func save(_ token: String, host: String) -> Bool {
        lock.withLock { tokens[host.lowercased()] = token }
        return true
    }

    @discardableResult
    func delete(host: String) -> Bool {
        lock.withLock { tokens[host.lowercased()] = nil }
        return true
    }
}

@Suite("Credential sources")
struct CredentialTests {
    private let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("gh-stub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// A stand-in for `gh` that prints a placeholder, or fails.
    private func cli(loggedIn: Bool) throws -> GitHubCLI {
        let url = directory.appendingPathComponent(loggedIn ? "gh-in" : "gh-out")
        try "#!/bin/sh\n\(loggedIn ? "echo placeholder-from-cli" : "exit 1")\n".write(
            to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return GitHubCLI(locations: [url.path])
    }

    private func store(_ token: String? = "placeholder-own-token") -> MemoryTokenStore {
        let store = MemoryTokenStore()
        if let token { store.save(token, host: "github.com") }
        return store
    }

    @Test("automatic: the GitHub CLI comes first")
    func cliFirst() async throws {
        let resolver = CredentialResolver(source: .automatic, cli: try cli(loggedIn: true), store: store())

        let resolved = try await resolver.resolve(host: "github.com")

        #expect(resolved.token == "placeholder-from-cli")
        #expect(resolved.origin == .githubCLI)
    }

    @Test("automatic: the own token is used when the CLI has none")
    func fallsBackToOwnToken() async throws {
        let resolver = CredentialResolver(source: .automatic, cli: try cli(loggedIn: false), store: store())

        let resolved = try await resolver.resolve(host: "github.com")

        #expect(resolved.token == "placeholder-own-token")
        #expect(resolved.origin == .ownToken)
    }

    @Test("own token only: the CLI is not asked")
    func ownTokenOnly() async throws {
        let resolver = CredentialResolver(source: .token, cli: try cli(loggedIn: true), store: store())

        #expect(try await resolver.resolve(host: "github.com").origin == .ownToken)
    }

    @Test("no source has a token: an auth error")
    func nothing() async throws {
        let automatic = CredentialResolver(source: .automatic, cli: try cli(loggedIn: false), store: store(nil))
        let ownOnly = CredentialResolver(source: .token, cli: try cli(loggedIn: true), store: store(nil))

        await #expect(throws: AdapterError.auth) { try await automatic.token(host: "github.com") }
        await #expect(throws: AdapterError.auth) { try await ownOnly.token(host: "github.com") }
    }

    @Test("a token belongs to one host")
    func perHost() async throws {
        let resolver = CredentialResolver(source: .token, cli: GitHubCLI(locations: []), store: store())

        #expect(try await resolver.token(host: "GitHub.com") == "placeholder-own-token")
        await #expect(throws: AdapterError.auth) { try await resolver.token(host: "github.example.com") }
    }
}
