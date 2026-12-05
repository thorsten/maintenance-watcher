import Foundation
import MaintenanceCore
import Testing

@testable import GitHubAdapter

@Suite("GitHub adapter: account rules")
struct AccountRulesTests {
    private let rules = GitHubAdapter.accountRules

    @Test("GitHub has no fixed host, a login of its own, a token from the CLI, and reports alerts and rights")
    func traits() {
        #expect(rules.platform == .gitHub)
        #expect(rules.fixedHost == nil)
        #expect(!rules.loginIsOrganization)
        #expect(rules.tokenFromCLI)
        #expect(rules.reportsAlertsAndRights)
        #expect(rules.linkPathPrefix(login: "octocat") == nil)
    }

    @Test("a login is letters, digits, - and _", arguments: ["octocat", "work-account", "handle_corp", "a", "0x"])
    func validLogin(_ login: String) {
        #expect(rules.isValidLogin(login))
    }

    @Test(
        "no login: an option, a dot, blanks, other alphabets, more than 100 characters",
        arguments: ["", "-user", "_x", "first.last", "a b", "ö", "a/b", String(repeating: "a", count: 101)])
    func invalidLogin(_ login: String) {
        #expect(!rules.isValidLogin(login))
    }

    @Test("an extra repository is owner/name on the account's host")
    func extraRepository() throws {
        let found = try #require(rules.extraRepository("acme/storefront", host: "ghe.example.com", login: "work"))

        #expect(found.host == "ghe.example.com")
        #expect(found.owner == "acme")
        #expect(found.name == "storefront")
        #expect(found.webURL.absoluteString == "https://ghe.example.com/acme/storefront")
    }

    @Test("anything but two parts is no repository", arguments: ["", "acme", "acme/", "/storefront", "a/b/c", "/"])
    func noRepository(_ entry: String) {
        #expect(rules.extraRepository(entry, host: "github.com", login: "") == nil)
    }
}
