import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// Adding and editing an Azure DevOps account, and which links its pull requests may open.
extension AppControllerTests {
    private static let dev = "dev.azure.com"

    private func azureAccount(_ id: String, organization: String) -> AppSettings.Account {
        AppSettings.Account(id: AccountID(id), platform: "azuredevops", host: Self.dev, login: organization)
    }

    private func azurePullRequest(organization: String, link: String? = nil) throws -> UpdatePullRequest {
        let base = try #require(MockData.pullRequests(now: testNow).first)
        let url = try #require(URL(string: "https://dev.azure.com/\(organization)/Web/_git/app"))
        let repository = RepositoryRef(host: Self.dev, owner: "\(organization)/Web", name: "app", webURL: url)
        let target = try #require(
            URL(string: link ?? "https://dev.azure.com/\(organization)/Web/_git/app/pullrequest/7"))
        return UpdatePullRequest(
            id: PullRequestID(platform: .azureDevOps, repository: repository, number: 7), repository: repository,
            number: 7, title: base.title, webURL: target, author: base.author, createdAt: base.createdAt,
            updatedAt: base.updatedAt, isDraft: false, origin: base.origin, updates: base.updates,
            updateType: base.updateType, isSecurity: false, ci: base.ci, review: base.review,
            mergeable: base.mergeable, agent: nil)
    }

    private func storeAlphaAndBeta() {
        var stored = AppSettings()
        stored.accounts = [azureAccount("alpha", organization: "alpha"), azureAccount("beta", organization: "beta")]
        store.save(stored)
    }

    @Test("an Azure DevOps account is added with the host forced, the token as credential, and selected")
    func addAzureDevOpsAccount() {
        let controller = makeController()

        let change = controller.addAccount(platform: .azureDevOps, host: "evil.example.com", login: " contoso ")

        #expect(change == .added(AccountID("added-1")))
        let account = controller.settings.accounts.last
        #expect(account?.platform == "azuredevops")
        #expect(account?.host == "dev.azure.com")
        #expect(account?.login == "contoso")
        #expect(account?.credentialSource == .token)
        #expect(controller.selectedAccount == AccountID("added-1"))
        #expect(controller.model.accounts.map(\.host) == ["github.com", "dev.azure.com"])
        #expect(controller.model.accounts.last?.linkPathPrefix == "contoso")
    }

    @Test("an organisation that is empty, an address or not a name is refused")
    func invalidOrganization() {
        let controller = makeController()

        for login in ["", "  ", "-a", "a-", "a.b", "https://dev.azure.com/contoso", "contoso.visualstudio.com"] {
            #expect(
                controller.addAccount(platform: .azureDevOps, host: "", login: login) == .invalidOrganization,
                "\(login)")
        }
        #expect(controller.settings.accounts.count == 1)
        let added = controller.addAccount(platform: .azureDevOps, host: "", login: "contoso")
        #expect(added != .duplicate && added != .invalidOrganization)
        #expect(controller.addAccount(platform: .azureDevOps, host: "", login: "Contoso") == .duplicate)
    }

    @Test("saving an edit to an invalid organisation is refused, and a valid one is applied")
    func editOrganization() {
        let controller = makeController()
        controller.addAccount(platform: .azureDevOps, host: "", login: "contoso")
        let id = AccountID("added-1")

        #expect(controller.updateAccount(id) { $0.login = "contoso.visualstudio.com" } == .invalidOrganization)
        #expect(controller.updateAccount(id) { $0.login = "" } == .invalidOrganization)
        #expect(controller.settingsAccount(id)?.login == "contoso")
        #expect(controller.updateAccount(id) { $0.login = "fabrikam" } == nil)
        #expect(controller.settingsAccount(id)?.login == "fabrikam")
    }

    @Test("the hint about the stored token shows while the organisation of an account with a token is edited")
    func otherOrganizationHint() {
        storeAlphaAndBeta()
        let controller = makeController()
        controller.selectedAccount = AccountID("alpha")
        controller.beginSettings()

        #expect(!controller.tokenKeptForOtherOrganization(controller.editedAccount))
        controller.editSelectedAccount { $0.login = "gamma" }
        #expect(!controller.tokenKeptForOtherOrganization(controller.editedAccount))
        controller.saveToken("placeholder-token-for-test", for: AccountID("alpha"))
        #expect(controller.tokenKeptForOtherOrganization(controller.editedAccount))
        controller.editSelectedAccount { $0.login = "alpha" }
        #expect(!controller.tokenKeptForOtherOrganization(controller.editedAccount))
    }

    @Test("the ignore help for Azure DevOps shows when the draft has such an account")
    func ignoreHelpShown() {
        storeAlphaAndBeta()
        let controller = makeController()
        controller.beginSettings()
        #expect(controller.hasAzureDevOpsAccount)
        controller.editDraft { $0.accounts = [.default] }
        #expect(!controller.hasAzureDevOpsAccount)
    }

    @Test("changing the organisation keeps the token and drops the list")
    func organizationChange() async {
        storeAlphaAndBeta()
        let controller = makeController()
        await controller.model.refresh()
        controller.saveToken("placeholder-token-for-test", for: AccountID("alpha"))
        controller.selectedAccount = AccountID("alpha")
        #expect(controller.model.states[AccountID("alpha")] != nil)
        controller.beginSettings()
        controller.editSelectedAccount { $0.login = "gamma" }
        controller.draftToken = "placeholder-new-token"

        #expect(!controller.needsTokenAgain(controller.editedAccount))
        #expect(controller.canSaveDraftToken)
        #expect(controller.updateAccount(AccountID("alpha")) { $0.login = "gamma" } == nil)

        #expect(controller.hasToken(for: AccountID("alpha")))
        #expect(controller.model.states[AccountID("alpha")] == nil)
        #expect(controller.model.states[AccountID("beta")] != nil)
    }

    @Test("changing the platform to or from Azure DevOps makes the token unreachable")
    func platformChange() {
        var stored = AppSettings()
        stored.accounts = [
            .default, AppSettings.Account(id: AccountID("work"), host: "dev.azure.com", login: "contoso"),
        ]
        store.save(stored)
        let controller = makeController()
        controller.saveToken("placeholder-token-for-test", for: AccountID("work"))
        var edited = AppSettings.Account(id: AccountID("work"), host: "dev.azure.com", login: "contoso")
        edited.platform = "azuredevops"
        #expect(controller.hostEdited(edited))
        #expect(controller.needsTokenAgain(edited))

        #expect(controller.updateAccount(AccountID("work")) { $0.platform = "azuredevops" } == nil)
        #expect(!controller.hasToken(for: AccountID("work")))
        controller.saveToken("placeholder-token-for-test", for: AccountID("work"))
        #expect(controller.hasToken(for: AccountID("work")))

        var back = edited
        back.platform = "gitlab"
        #expect(controller.needsTokenAgain(back))
    }

    @Test("a pull request opens under the organisation of its account, and under no other")
    func linksFollowTheOrganization() throws {
        storeAlphaAndBeta()
        let controller = makeController()
        let model = controller.model
        let own = try azurePullRequest(organization: "alpha")
        let other = try azurePullRequest(organization: "gamma")
        let crossed = try azurePullRequest(
            organization: "alpha", link: "https://dev.azure.com/beta/Web/_git/app/pullrequest/7")
        let sibling = try azurePullRequest(
            organization: "alpha", link: "https://dev.azure.com/alpha-evil/Web/_git/app/pullrequest/7")

        #expect(model.allowsLink(of: own))
        #expect(model.allowsLink(of: try azurePullRequest(organization: "BETA")))
        #expect(!model.allowsLink(of: other))
        #expect(!model.allowsLink(of: crossed))
        #expect(!model.allowsLink(of: sibling))
        #expect(!model.open(crossed))
        #expect(!model.copyLink(of: crossed))
        #expect(model.open(own))
    }

    @Test("a link from a notification follows the same rule")
    func notificationLinks() throws {
        storeAlphaAndBeta()
        let model = makeController().model

        #expect(model.allowsLink(try #require(URL(string: "https://dev.azure.com/alpha/Web/_git/app/pullrequest/1"))))
        #expect(model.allowsLink(try #require(URL(string: "https://dev.azure.com/Beta/Web"))))
        #expect(!model.allowsLink(try #require(URL(string: "https://dev.azure.com/gamma/Web/_git/app/pullrequest/1"))))
        #expect(!model.allowsLink(try #require(URL(string: "https://dev.azure.com/"))))
    }

    @Test("ignoring an Azure DevOps repository hides that organisation's row only")
    func ignoreByFullName() async throws {
        storeAlphaAndBeta()
        factory.adapters[AccountID("alpha")] = MockAdapter(pullRequests: [try azurePullRequest(organization: "alpha")])
        factory.adapters[AccountID("beta")] = MockAdapter(pullRequests: [try azurePullRequest(organization: "beta")])
        let controller = makeController()
        await controller.model.refresh()
        let alpha = try #require(controller.model.visibleRows.first { $0.repository.owner == "alpha/Web" })

        controller.ignoreRepository(of: alpha)

        #expect(controller.settings.scope.ignoredRepositories == ["alpha/Web/app"])
        #expect(controller.model.visibleRows.map(\.repository.owner) == ["beta/Web"])
    }

    @Test("the GitHub and GitLab link rule is unchanged")
    func hostOnlyRule() throws {
        let controller = makeController()
        let row = try #require(controller.model.visibleRows.first ?? MockData.pullRequests(now: testNow).first)

        #expect(controller.model.allowsLink(row.webURL))
    }
}
