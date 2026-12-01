import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("Credential sources")
struct CredentialTests {
    private let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("gh-stub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// A stand-in for `gh` that prints a placeholder, or fails.
    private func cli(loggedIn: Bool) throws -> GitHubCLI {
        try cli(body: loggedIn ? "echo placeholder-from-cli" : "exit 1", name: loggedIn ? "gh-in" : "gh-out")
    }

    private func cli(body: String, name: String) throws -> GitHubCLI {
        let url = directory.appendingPathComponent(name)
        try "#!/bin/sh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return GitHubCLI(locations: [url.path])
    }

    private func account(
        _ id: String = "primary", host: String = "github.com", login: String = "",
        source: AppSettings.CredentialSource = .automatic
    ) -> AppSettings.Account {
        var account = AppSettings.Account(id: AccountID(id))
        account.host = host
        account.login = login
        account.credentialSource = source
        return account
    }

    private func key(_ id: String = "primary", host: String = "github.com") -> TokenKey {
        TokenKey(account(id, host: host))
    }

    private func store(_ token: String? = "placeholder-own-token") -> MemoryTokenStore {
        let store = MemoryTokenStore()
        if let token { store.save(token, for: key()) }
        return store
    }

    // MARK: Resolver

    @Test("automatic: the GitHub CLI comes first")
    func cliFirst() async throws {
        let resolver = CredentialResolver(account: account(), cli: try cli(loggedIn: true), store: store())

        let resolved = try await resolver.resolve()

        #expect(resolved.token == "placeholder-from-cli")
        #expect(resolved.origin == .githubCLI)
    }

    @Test("automatic: the own token is used when the CLI has none")
    func fallsBackToOwnToken() async throws {
        let resolver = CredentialResolver(account: account(), cli: try cli(loggedIn: false), store: store())

        let resolved = try await resolver.resolve()

        #expect(resolved.token == "placeholder-own-token")
        #expect(resolved.origin == .ownToken)
    }

    @Test("no source has a token: an auth error")
    func nothing() async throws {
        let automatic = CredentialResolver(account: account(), cli: try cli(loggedIn: false), store: store(nil))
        let ownOnly = CredentialResolver(
            account: account(source: .token), cli: try cli(loggedIn: true), store: store(nil)
        )

        await #expect(throws: AdapterError.auth) { try await automatic.token() }
        await #expect(throws: AdapterError.auth) { try await ownOnly.token() }
    }

    @Test("a GitLab account uses the keychain token and never asks the CLI")
    func gitLabNeverAsksCLI() async throws {
        let marker = directory.appendingPathComponent("gitlab-called").path
        let echoing = try cli(body: #"touch '\#(marker)'; echo "placeholder-from-cli""#, name: "gh-gitlab")
        var lab = account("lab", host: "gitlab.example.com")
        lab.platform = "gitlab"
        let tokens = MemoryTokenStore()
        tokens.save("placeholder-gitlab-token", for: TokenKey(lab))

        let resolved = try await CredentialResolver(account: lab, cli: echoing, store: tokens).resolve()
        await #expect(throws: AdapterError.auth) {
            try await CredentialResolver(account: lab, cli: echoing, store: MemoryTokenStore()).token()
        }

        #expect(resolved.token == "placeholder-gitlab-token")
        #expect(resolved.origin == .ownToken)
        #expect(!FileManager.default.fileExists(atPath: marker))
    }

    @Test("the resolver asks the CLI for the account's login")
    func resolverUsesLogin() async throws {
        let marker = directory.appendingPathComponent("was-called").path
        let echoing = try cli(body: #"touch '\#(marker)'; echo "placeholder for: $*""#, name: "gh-echo")

        let ownOnly = CredentialResolver(account: account(source: .token), cli: echoing, store: store())
        #expect(try await ownOnly.resolve().origin == .ownToken)
        #expect(!FileManager.default.fileExists(atPath: marker))

        let automatic = CredentialResolver(account: account(login: "octo_corp"), cli: echoing, store: store(nil))
        #expect(try await automatic.token() == "placeholder for: auth token --hostname github.com --user octo_corp")
    }

    @Test("the resolver hands out the own token only for the account's host")
    func resolverPerHost() async throws {
        let tokens = store()
        let saved = CredentialResolver(
            account: account(host: "GitHub.com", source: .token), cli: GitHubCLI(locations: []), store: tokens
        )
        let other = CredentialResolver(
            account: account(host: "github.example.com", source: .token), cli: GitHubCLI(locations: []),
            store: tokens
        )

        #expect(try await saved.token() == "placeholder-own-token")
        await #expect(throws: AdapterError.auth) { try await other.token() }
    }

    // MARK: Store

    @Test("a token is handed out only for the host it was saved for")
    func onlyForHost() {
        let tokens = MemoryTokenStore()
        tokens.save("placeholder-token-alpha", for: key("alpha"))

        #expect(tokens.token(for: key("alpha", host: "evil.example.com")) == nil)
        #expect(!tokens.hasToken(for: key("alpha", host: "evil.example.com")))
        #expect(tokens.token(for: key("alpha", host: "GitHub.com")) == "placeholder-token-alpha")
        #expect(tokens.hasToken(for: key("alpha", host: "GitHub.com")))
    }

    @Test("saving for a new host forgets the token of the old one")
    func newHostForgetsOld() {
        let tokens = MemoryTokenStore()
        tokens.save("placeholder-token-one", for: key("alpha", host: "github.com"))
        tokens.save("placeholder-token-two", for: key("alpha", host: "ghe.example.com"))

        #expect(tokens.token(for: key("alpha", host: "github.com")) == nil)
        #expect(tokens.token(for: key("alpha", host: "ghe.example.com")) == "placeholder-token-two")
    }

    @Test("two accounts on one host have their own tokens")
    func twoAccountsOneHost() {
        let tokens = MemoryTokenStore()
        tokens.save("placeholder-token-alpha", for: key("alpha"))
        tokens.save("placeholder-token-beta", for: key("beta"))

        #expect(tokens.token(for: key("alpha")) == "placeholder-token-alpha")
        #expect(tokens.token(for: key("beta")) == "placeholder-token-beta")

        tokens.delete(account: AccountID("alpha"))

        #expect(tokens.token(for: key("alpha")) == nil)
        #expect(tokens.token(for: key("beta")) == "placeholder-token-beta")
    }

    @Test("an account id that looks like a layout cannot reach another account's token")
    func separatorInId() {
        let tokens = MemoryTokenStore()
        var tricky = account("alpha|github")
        tricky.platform = "github.com"
        tokens.save("placeholder-token-alpha", for: key("alpha", host: "github.com|github.com"))

        #expect(tokens.token(for: TokenKey(tricky)) == nil)
        tokens.delete(account: AccountID("alpha|github"))
        #expect(tokens.token(for: key("alpha", host: "github.com|github.com")) == "placeholder-token-alpha")
    }

    @Test("the primary account finds the old entry and takes it over")
    func legacyTakeOver() {
        let tokens = MemoryTokenStore()
        tokens.seedLegacy("placeholder-legacy-token", host: "github.com")

        #expect(tokens.hasToken(for: key()))
        #expect(tokens.token(for: key()) == "placeholder-legacy-token")
        #expect(tokens.storedToken(for: key()) == "placeholder-legacy-token")
    }

    @Test("only the primary account reads the old entry")
    func legacyOnlyPrimary() {
        let tokens = MemoryTokenStore()
        tokens.seedLegacy("placeholder-legacy-token", host: "github.com")

        #expect(tokens.token(for: key("second")) == nil)
        #expect(!tokens.hasToken(for: key("second")))
    }

    @Test("the old entry is not used for another host")
    func legacyOnlyItsHost() {
        let tokens = MemoryTokenStore()
        tokens.seedLegacy("placeholder-legacy-token", host: "github.com")

        #expect(tokens.token(for: key(host: "ghe.example.com")) == nil)
        #expect(!tokens.hasToken(for: key(host: "ghe.example.com")))
    }

    @Test("the old entry is not used for another platform")
    func legacyOnlyGitHub() {
        let tokens = MemoryTokenStore()
        tokens.seedLegacy("placeholder-legacy-token", host: "github.com")
        var other = account()
        other.platform = "gitlab"

        #expect(tokens.token(for: TokenKey(other)) == nil)
        #expect(!tokens.hasToken(for: TokenKey(other)))
        #expect(TokenLayout.legacyAttribute(for: TokenKey(other)) == nil)
        #expect(tokens.storedToken(for: TokenKey(other)) == nil)
    }

    @Test("the primary account finds the old entry when its host is written in another case")
    func legacyAnyCase() {
        let tokens = MemoryTokenStore()
        tokens.seedLegacy("placeholder-legacy-token", host: "github.com")

        #expect(tokens.hasToken(for: key(host: "GitHub.com")))
        #expect(tokens.token(for: key(host: "GitHub.com")) == "placeholder-legacy-token")
        #expect(tokens.storedToken(for: key()) == "placeholder-legacy-token")
    }

    @Test("saving a token for the primary account retires the old entry")
    func saveRetiresLegacy() {
        let tokens = MemoryTokenStore()
        tokens.seedLegacy("placeholder-legacy-token", host: "github.com")
        _ = tokens.token(for: key())

        tokens.save("placeholder-token-ghe", for: key(host: "ghe.example.com"))

        #expect(tokens.token(for: key()) == nil)
        #expect(!tokens.hasToken(for: key()))
        #expect(!tokens.hasLegacy(host: "github.com"))
    }

    @Test("taking over the old entry leaves it in place")
    func takeOverKeepsLegacy() {
        let tokens = MemoryTokenStore()
        tokens.seedLegacy("placeholder-legacy-token", host: "github.com")

        _ = tokens.token(for: key())

        #expect(tokens.hasLegacy(host: "github.com"))
        #expect(tokens.storedToken(for: key()) == "placeholder-legacy-token")
    }

    @Test("removing the primary account's token removes the old entry too")
    func legacyRemoved() {
        let tokens = MemoryTokenStore()
        tokens.seedLegacy("placeholder-legacy-token", host: "github.com")
        _ = tokens.token(for: key())

        tokens.delete(account: .primary)

        #expect(tokens.token(for: key()) == nil)
        #expect(!tokens.hasToken(for: key()))
        #expect(tokens.token(for: key("second")) == nil)
        #expect(tokens.isEmpty)
    }
}
