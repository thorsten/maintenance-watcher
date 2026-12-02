import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// The wording of an Azure DevOps account in the settings form.
extension DisplayTextTests {
    @Test("an Azure DevOps account has its own platform name, labels and refusal, shown under the organisation")
    func azureDevOpsTexts() {
        let english = Strings(language: .en)
        let german = Strings(language: .de)
        let azure = AppSettings.Account(
            id: AccountID("az"), platform: "azuredevops", host: "dev.azure.com", login: "contoso")
        let refusal = AppController.AccountChange.invalidOrganization

        #expect(Platform.azureDevOps.displayName(english) == "Azure DevOps")
        #expect(Platform.azureDevOps.usesOrganization)
        #expect(!Platform.gitHub.usesOrganization && !Platform.gitLab.usesOrganization)
        #expect(english(.accountOrganization) == "Organisation" && german(.accountOrganization) == "Organisation")
        #expect(english(.accountOrganizationPrompt) == "contoso")
        #expect(azure.extraRepositoriesKey == .scopeExtraAzureDevOps)
        #expect(english(.scopeExtraAzureDevOps) == "Extra repositories (project/repository)")
        #expect(german(.scopeExtraAzureDevOps) == "Zusätzliche Repositories (Projekt/Repository)")
        #expect(azure.ownersKey == .scopeProjects)
        #expect(english(azure.ownersKey) == "Projects" && german(azure.ownersKey) == "Projekte")
        #expect(AppSettings.Account.default.ownersKey == .scopeOwners)
        #expect(azure.tokenHelpKey == .accountTokenHelpAzureDevOps)
        #expect(AppSettings.Account.default.tokenHelpKey == .accountTokenPermissions)
        #expect(refusal.messageKey(for: .azureDevOps) == .accountInvalidOrganization)
        #expect(refusal.field == .organization)
    }
}
