import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

@Suite("Azure DevOps adapter: account rules")
struct AccountRulesTests {
    private let rules = AzureDevOpsAdapter.accountRules

    @Test("Azure DevOps has one host, an organisation as login that starts every link, no CLI, no alerts or rights")
    func traits() {
        #expect(rules.platform == .azureDevOps)
        #expect(rules.fixedHost == "dev.azure.com")
        #expect(rules.loginIsOrganization)
        #expect(!rules.tokenFromCLI)
        #expect(!rules.reportsAlertsAndRights)
        #expect(rules.linkPathPrefix(login: "contoso") == "contoso")
    }

    @Test("the login is an organisation name", arguments: ["contoso", "my-org", "a", "org2"])
    func validLogin(_ login: String) {
        #expect(rules.isValidLogin(login))
    }

    @Test(
        "no organisation",
        arguments: ["", "-org", "org-", "bad/org", "my org", "örg", "dev.azure.com", String(repeating: "a", count: 51)])
    func invalidLogin(_ login: String) {
        #expect(!rules.isValidLogin(login))
    }

    @Test("an extra repository is project/repository, split at the first slash, with every part encoded")
    func extraRepository() throws {
        let found = try #require(rules.extraRepository("My Project/app/tools", host: "dev.azure.com", login: "contoso"))

        #expect(found.host == "dev.azure.com")
        #expect(found.owner == "contoso/My Project")
        #expect(found.name == "app/tools")
        #expect(found.webURL.absoluteString == "https://dev.azure.com/contoso/My%20Project/_git/app%2Ftools")
    }

    @Test(
        "no repository: one part, an empty part, a dot part, a control character, no organisation",
        arguments: ["", "Web", "Web/", "/app", "../app", "Web/..", "./app", "Web/a\u{7}b"])
    func noRepository(_ entry: String) {
        #expect(rules.extraRepository(entry, host: "dev.azure.com", login: "contoso") == nil)
        #expect(rules.extraRepository("Web/app", host: "dev.azure.com", login: "") == nil)
    }
}
