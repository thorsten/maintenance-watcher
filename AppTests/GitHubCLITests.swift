import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

/// Runs against small shell scripts that stand in for `gh`. The real `gh` and its token are never touched.
@Suite("GitHub CLI token lookup")
struct GitHubCLITests {
    private let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("gh-stub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func script(_ name: String, _ body: String) throws -> String {
        let url = directory.appendingPathComponent(name)
        try "#!/bin/sh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    private func authError(_ cli: GitHubCLI, host: String = "github.com") async -> Bool {
        do {
            _ = try await cli.token(host: host)
            return false
        } catch {
            return error as? AdapterError == .auth
        }
    }

    @Test("asks gh for the token of the host and trims the output")
    func readsToken() async throws {
        let path = try script("gh", #"echo "  placeholder for: $*  ""#)

        let token = try await GitHubCLI(locations: [path]).token(host: "github.example.com")

        #expect(token == "placeholder for: auth token --hostname github.example.com")
    }

    @Test("uses the first location that exists; a path from the settings comes first")
    func lookupOrder() async throws {
        let homebrew = try script("gh-homebrew", "echo from-homebrew")
        let custom = try script("gh-custom", "echo from-custom")
        let missing = directory.appendingPathComponent("nowhere").path

        #expect(try await GitHubCLI(locations: [missing, homebrew]).token(host: "github.com") == "from-homebrew")
        #expect(
            try await GitHubCLI(customPath: custom, locations: [homebrew]).token(host: "github.com") == "from-custom")
        #expect(try await GitHubCLI(customPath: "", locations: [homebrew]).token(host: "github.com") == "from-homebrew")
        #expect(GitHubCLI().locations == ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"])
    }

    @Test("gh missing, not logged in or silent is an auth error")
    func failures() async throws {
        let notLoggedIn = try script("gh-logged-out", "echo 'no oauth token found' >&2; exit 1")
        let silent = try script("gh-silent", "exit 0")
        let notExecutable = directory.appendingPathComponent("gh-plain").path
        try "echo x".write(toFile: notExecutable, atomically: true, encoding: .utf8)

        #expect(await authError(GitHubCLI(locations: [])))
        #expect(await authError(GitHubCLI(locations: [notExecutable])))
        #expect(await authError(GitHubCLI(locations: [notLoggedIn])))
        #expect(await authError(GitHubCLI(locations: [silent])))
    }

    @Test(
        "a host that is not a host name never reaches the command line",
        arguments: ["", "--help", "-h", "a b", "x;y", "a/b"])
    func invalidHost(_ host: String) async throws {
        let marker = directory.appendingPathComponent("was-called").path
        let path = try script("gh", "touch '\(marker)'; echo token")

        #expect(await authError(GitHubCLI(locations: [path]), host: host))
        #expect(!FileManager.default.fileExists(atPath: marker))
    }

    @Test("without a login gh is asked for the host's active account")
    func withoutLogin() {
        #expect(GitHubCLI.arguments(host: "github.com", login: "") == ["auth", "token", "--hostname", "github.com"])
        #expect(GitHubCLI.arguments(host: "github.com", login: "  ") == ["auth", "token", "--hostname", "github.com"])
    }

    @Test("with a login gh is asked for that account")
    func withLogin() {
        #expect(
            GitHubCLI.arguments(host: "github.com", login: "octo_corp")
                == ["auth", "token", "--hostname", "github.com", "--user", "octo_corp"]
        )
    }

    @Test(
        "a login that could be read as an option is never passed on",
        arguments: ["-u", "--hostname=x", "a b", "a;b", "_a", String(repeating: "a", count: 101)])
    func invalidLogin(_ login: String) {
        #expect(GitHubCLI.arguments(host: "github.com", login: login) == nil)
        #expect(!GitHubCLI.isValidLogin(login))
    }

    @Test("logins of managed accounts are valid", arguments: ["octo-cat", "octo_corp", "0x"])
    func validLogin(_ login: String) {
        #expect(GitHubCLI.isValidLogin(login))
    }

    @Test("an invalid login is treated as not logged in")
    func invalidLoginIsNotLoggedIn() async throws {
        let marker = directory.appendingPathComponent("was-called").path
        let path = try script("gh", "touch '\(marker)'; echo token")

        await #expect(throws: AdapterError.auth) {
            try await GitHubCLI(locations: [path]).token(host: "github.com", login: "-u")
        }
        #expect(!FileManager.default.fileExists(atPath: marker))
    }

    @Test("the login reaches gh after the host")
    func passesLogin() async throws {
        let path = try script("gh", #"echo "$*""#)

        let output = try await GitHubCLI(locations: [path]).token(host: "github.com", login: "octo_corp")

        #expect(output == "auth token --hostname github.com --user octo_corp")
    }

    @Test("a gh that does not answer is ended after the timeout and counts as not logged in")
    func timesOut() async throws {
        // `exec` so that the stand-in is the process that holds the pipe, as `gh` itself would be.
        let path = try script("gh-hangs", "exec sleep 30")
        let started = Date()

        #expect(await authError(GitHubCLI(locations: [path], timeout: 0.3)))
        #expect(Date().timeIntervalSince(started) < 10)
    }

    @Test("cancelling the lookup ends gh")
    func cancellationEndsProcess() async throws {
        let path = try script("gh-hangs", "exec sleep 30")
        let cli = GitHubCLI(locations: [path], timeout: 60)
        let started = Date()

        let lookup = Task { try await cli.token(host: "github.com") }
        try await Task.sleep(for: .milliseconds(200))
        lookup.cancel()

        await #expect(throws: AdapterError.auth) { try await lookup.value }
        #expect(Date().timeIntervalSince(started) < 10)
    }

    @Test("gh gets ten seconds by default")
    func defaultTimeout() {
        #expect(GitHubCLI().timeout == 10)
    }
}
