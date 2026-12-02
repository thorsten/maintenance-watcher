import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("the name an account is shown under after sign-in")
struct AccountNameTests {
    private let identity = "11111111-2222-3333-4444-555555555555"

    @Test("an Azure DevOps account shows the display name, because its login is the identity's id")
    func azureShowsDisplayName() {
        let info = AccountInfo(login: identity, displayName: "Tessa Tester")
        #expect(info.shownName(on: .azureDevOps) == "Tessa Tester")
    }

    @Test("without a display name an Azure DevOps account falls back to the id", arguments: [nil, "", "   "])
    func azureFallsBack(displayName: String?) {
        let info = AccountInfo(login: identity, displayName: displayName)
        #expect(info.shownName(on: .azureDevOps) == identity)
    }

    @Test("GitHub, GitLab and an unknown platform show the login", arguments: [Platform.gitHub, .gitLab, nil])
    func othersShowLogin(platform: Platform?) {
        let info = AccountInfo(login: "octocat", displayName: "The Octocat")
        #expect(info.shownName(on: platform) == "octocat")
    }
}
