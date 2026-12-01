import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("Settings: accounts")
struct AccountSettingsTests {
    private func decode(_ json: String) throws -> AppSettings {
        try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
    }

    private func account(_ id: String, host: String = "github.com", login: String = "") -> AppSettings.Account {
        var account = AppSettings.Account(id: AccountID(id))
        account.host = host
        account.login = login
        return account
    }

    @Test("a version 1 file becomes one account named primary")
    func versionOne() throws {
        let settings = try decode(
            """
            {"schema_version":1,
             "account":{"host":"ghe.example.com","credential_source":"token","gh_path":"/x/gh"},
             "scope":{"excluded_owners":["acme"],"extra_repositories":["a/b"],"include_forks":true,
                      "ignored_packages":["left-pad"]}}
            """
        )

        #expect(settings.accounts.count == 1)
        let account = try #require(settings.accounts.first)
        #expect(account.id == .primary)
        #expect(account.platform == "github")
        #expect(account.host == "ghe.example.com")
        #expect(account.credentialSource == .token)
        #expect(account.ghPath == "/x/gh")
        #expect(account.login == "")
        #expect(account.scope.excludedOwners == ["acme"])
        #expect(account.scope.extraRepositories == ["a/b"])
        #expect(account.scope.includeForks)
        #expect(!account.scope.includeArchived)
        #expect(settings.scope.ignoredPackages == ["left-pad"])
    }

    @Test("an empty file gives the default account")
    func emptyFile() throws {
        #expect(try decode("{}").accounts == [.default])
    }

    @Test("an empty account list gives the default account")
    func emptyList() throws {
        #expect(try decode(#"{"accounts":[]}"#).accounts == [.default])
    }

    @Test("an entry without an id is dropped")
    func withoutID() throws {
        let settings = try decode(
            #"{"accounts":[{"host":"ghe.example.com"},{"id":"work","host":"github.com","login":"work"}]}"#
        )

        #expect(settings.accounts.map(\.id) == [AccountID("work")])
    }

    @Test("of two entries with the same id the later is dropped")
    func sameID() throws {
        let settings = try decode(
            #"{"accounts":[{"id":"a","host":"first.example.com"},{"id":"a","host":"second.example.com"}]}"#
        )

        #expect(settings.accounts.map(\.host) == ["first.example.com"])
    }

    @Test("of two entries with the same platform, host and login the later is dropped, whatever the case")
    func sameIdentity() throws {
        let settings = try decode(
            """
            {"accounts":[{"id":"a","host":"github.com","login":"Work"},
                         {"id":"b","host":"GitHub.com","login":"work"}]}
            """
        )

        #expect(settings.accounts.map(\.id) == [AccountID("a")])
    }

    @Test("an unknown platform stays in the file but is not used")
    func unknownPlatform() throws {
        let settings = try decode(
            """
            {"accounts":[{"id":"a","platform":"github","host":"github.com"},
                         {"id":"b","platform":"gitea","host":"git.example.com"}]}
            """
        )

        #expect(settings.accounts.count == 2)
        #expect(settings.usableAccounts.map(\.id) == [AccountID("a")])
        #expect(settings.accounts[0].knownPlatform == .gitHub)
        #expect(settings.accounts[1].knownPlatform == nil)

        let object = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any]
        )
        let entries = try #require(object["accounts"] as? [[String: Any]])
        #expect(entries.count == 2)
        #expect(entries[1]["id"] as? String == "b")
        #expect(entries[1]["platform"] as? String == "gitea")
    }

    @Test("when accounts exist the old account key is ignored")
    func accountsWin() throws {
        let settings = try decode(
            """
            {"account":{"host":"old.example.com"},
             "scope":{"excluded_owners":["old"]},
             "accounts":[{"id":"new","host":"new.example.com"}]}
            """
        )

        #expect(settings.accounts.count == 1)
        #expect(settings.accounts[0].id == AccountID("new"))
        #expect(settings.accounts[0].host == "new.example.com")
        #expect(settings.accounts[0].scope.excludedOwners.isEmpty)
    }

    @Test("canAdd refuses a duplicate and accepts another login on the same host")
    func canAdd() {
        var settings = AppSettings()
        settings.accounts = [account("a", login: "work")]

        #expect(!settings.canAdd(account("b", host: "GitHub.com", login: "WORK")))
        #expect(settings.canAdd(account("b", login: "private")))
        #expect(settings.canAdd(account("b")))
    }

    @Test("the display name shows the login only when it is set")
    func displayName() {
        #expect(account("a").displayName == "github.com")
        #expect(account("a", login: "work").displayName == "github.com (work)")
    }

    @Test("the settings survive a JSON round trip")
    func roundTrip() throws {
        var first = account("primary", host: "ghe.example.com", login: "octo")
        first.credentialSource = .token
        first.ghPath = "/x/gh"
        first.scope = AppSettings.FetchScope(
            excludedOwners: ["acme"], extraRepositories: ["a/b"], includeForks: true, includeArchived: true
        )
        var second = account("2F7C", login: "work")
        second.platform = "gitea"
        var settings = AppSettings()
        settings.accounts = [first, second]
        settings.scope.ignoredRepositories = ["acme/infra"]
        settings.scope.ignoredPackages = ["vite"]

        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))

        #expect(decoded == settings)
    }

    @Test("the adapter scope of an account builds its extra repositories on its own host")
    func adapterScope() throws {
        var account = account("a", host: "ghe.example.com")
        account.scope.extraRepositories = ["a/b", "nonsense"]

        let extras = account.adapterScope.extraRepositories

        #expect(extras.count == 1)
        let extra = try #require(extras.first)
        #expect(extra.host == "ghe.example.com")
        #expect(extra.webURL.absoluteString == "https://ghe.example.com/a/b")
    }
}
