import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("Settings: Azure DevOps accounts")
struct AzureDevOpsAccountSettingsTests {
    private func decode(_ json: String) throws -> AppSettings {
        try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
    }

    private func azure(
        organization: String = "contoso", extras: [String] = [], host: String = "dev.azure.com"
    ) -> AppSettings.Account {
        var account = AppSettings.Account(
            id: AccountID("azure-\(organization)"), platform: "azuredevops", host: host, login: organization)
        account.scope.extraRepositories = extras
        return account
    }

    @Test("azuredevops is known whatever its case; azure still is not")
    func knownPlatform() throws {
        let settings = try decode(
            """
            {"accounts":[{"id":"a","platform":"azuredevops","host":"dev.azure.com","login":"alpha"},
                         {"id":"b","platform":"AzureDevOps","host":"dev.azure.com","login":"beta"},
                         {"id":"c","platform":"azure","host":"dev.azure.com","login":"gamma"}]}
            """
        )

        #expect(settings.accounts.map(\.knownPlatform) == [.azureDevOps, .azureDevOps, nil])
        #expect(settings.accounts.map(\.platform) == ["azuredevops", "azuredevops", "azure"])
        #expect(settings.usableAccounts.map(\.id) == [AccountID("a"), AccountID("b")])
        #expect(AppSettings.Account.platforms == [.gitHub, .gitLab, .azureDevOps])
        #expect(AppSettings.Account.storedName(of: .azureDevOps) == "azuredevops")
    }

    @Test("normalizing forces the host and trims the organisation")
    func normalized() {
        let account = azure(organization: " contoso ", host: "Evil.Example.com").normalized

        #expect(account.host == "dev.azure.com")
        #expect(account.login == "contoso")
        #expect(account.organization == "contoso")
        #expect(account.linkPathPrefix == "contoso")
    }

    @Test("only Azure DevOps has an organisation and a link prefix")
    func organization() {
        #expect(AppSettings.Account.default.organization == nil)
        #expect(AppSettings.Account.default.linkPathPrefix == nil)
        let lab = AppSettings.Account(id: AccountID("l"), platform: "gitlab", host: "gitlab.example.com", login: "x")
        #expect(lab.organization == nil)
        #expect(lab.linkPathPrefix == nil)
        #expect(lab.normalized.host == "gitlab.example.com")
    }

    @Test("Azure DevOps never uses the CLI and reports no alerts")
    func usesCLI() {
        #expect(!azure().usesCLI)
        #expect(!azure().reportsAlertsAndRights)
    }

    @Test("the identity differs for two organisations, and the same organisation cannot be added twice")
    func identity() {
        #expect(azure(organization: "alpha").identity != azure(organization: "beta").identity)
        var settings = AppSettings()
        settings.accounts = [.default, azure(organization: "alpha")]

        #expect(!settings.canAdd(azure(organization: "Alpha")))
        #expect(settings.canAdd(azure(organization: "beta")))
        #expect(azure().displayName == "dev.azure.com (contoso)")
    }

    @Test("an Azure DevOps account round-trips unchanged")
    func roundTrip() throws {
        var settings = AppSettings()
        settings.accounts = [.default, azure(extras: ["My Project/my repo"])]

        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))

        #expect(again == settings)
    }

    @Test("an extra repository is project/repository under the organisation, split at the first slash")
    func scope() {
        let refs = azure(extras: ["My Project/my repo", "a/b/c"]).adapterScope.extraRepositories

        #expect(refs.map(\.host) == ["dev.azure.com", "dev.azure.com"])
        #expect(refs.map(\.owner) == ["contoso/My Project", "contoso/a"])
        #expect(refs.map(\.name) == ["my repo", "b/c"])
        #expect(refs.map(\.fullName) == ["contoso/My Project/my repo", "contoso/a/b/c"])
        #expect(
            refs.map(\.webURL.absoluteString) == [
                "https://dev.azure.com/contoso/My%20Project/_git/my%20repo",
                "https://dev.azure.com/contoso/a/_git/b%2Fc",
            ])
    }

    @Test("an entry without both parts, or with a control character, is left out")
    func scopeLeavesOut() {
        let refs = azure(extras: [
            "", "x", "/r", "p/", "p/r\u{7}", "p\n/r", "p/\u{0}r", "../r", "p/..", "./r", "p/.", "ok/fine",
        ])
        .adapterScope.extraRepositories

        #expect(refs.map(\.fullName) == ["contoso/ok/fine"])
    }
}
