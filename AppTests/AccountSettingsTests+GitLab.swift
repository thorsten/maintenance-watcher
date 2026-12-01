import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("Settings: GitLab accounts")
struct GitLabAccountSettingsTests {
    private func decode(_ json: String) throws -> AppSettings {
        try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
    }

    private func gitLab(extras: [String], host: String = "gitlab.example.com") -> AppSettings.Account {
        var account = AppSettings.Account(id: AccountID("lab"), platform: "gitlab", host: host)
        account.scope.extraRepositories = extras
        return account
    }

    @Test("gitlab is a known platform whatever its case; azure is not")
    func knownPlatform() throws {
        let settings = try decode(
            """
            {"accounts":[{"id":"a","platform":"gitlab","host":"gitlab.example.com"},
                         {"id":"b","platform":"GitLab","host":"gitlab.example.org"},
                         {"id":"c","platform":"azure","host":"dev.example.com"}]}
            """
        )

        #expect(settings.accounts.map(\.knownPlatform) == [.gitLab, .gitLab, nil])
        #expect(settings.usableAccounts.map(\.id) == [AccountID("a"), AccountID("b")])
    }

    @Test("only GitHub uses the CLI")
    func usesCLI() {
        #expect(AppSettings.Account.default.usesCLI)
        #expect(!gitLab(extras: []).usesCLI)
        #expect(!AppSettings.Account(id: AccountID("x"), platform: "azure").usesCLI)
    }

    @Test("a version 2 file with a GitLab account loads and saves unchanged")
    func roundTrip() throws {
        let settings = try decode(
            """
            {"schema_version":2,"accounts":[
              {"id":"primary","platform":"github","host":"github.com"},
              {"id":"lab","platform":"gitlab","host":"gitlab.example.com","login":"work","credential_source":"token",
               "scope":{"excluded_owners":["x"],"extra_repositories":["g/s/p"]}}]}
            """
        )

        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))

        #expect(again == settings)
        #expect(again.accounts[1].platform == "gitlab")
        #expect(again.accounts[1].host == "gitlab.example.com")
        #expect(again.accounts[1].scope.extraRepositories == ["g/s/p"])
    }

    @Test("a GitLab account keeps the paths that are valid, with any depth of two or more parts")
    func gitLabScope() {
        let account = gitLab(extras: ["group/project", "group/sub/project", "single", "a/../b", "a b/c", ""])

        let refs = account.adapterScope.extraRepositories

        #expect(refs.map(\.owner) == ["group", "group/sub"])
        #expect(refs.map(\.name) == ["project", "project"])
        #expect(refs.map(\.host) == ["gitlab.example.com", "gitlab.example.com"])
        #expect(
            refs.map(\.webURL.absoluteString) == [
                "https://gitlab.example.com/group/project", "https://gitlab.example.com/group/sub/project",
            ])
    }

    @Test("a GitLab path obeys the alphabet and the length of the adapter")
    func gitLabPathRules() {
        let long = Array(repeating: "a", count: 128).joined(separator: "/")  // 255 characters
        let tooLong = long + "b"
        let account = gitLab(extras: [
            "a.b/c-d_e", "a//b", "a/./b", "/a/b", "a/b/", "a/b?x", "a/b#x", "a/ü", long, tooLong,
        ])

        #expect(
            account.adapterScope.extraRepositories.map { "\($0.owner)/\($0.name)" } == ["a.b/c-d_e", long])
    }

    @Test("a GitHub account still leaves out a path of three parts")
    func gitHubScope() {
        var account = AppSettings.Account(id: AccountID("gh"))
        account.scope.extraRepositories = ["a/b", "a/b/c", "single"]

        #expect(account.adapterScope.extraRepositories.map(\.name) == ["b"])
    }
}
