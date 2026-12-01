import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// Adding a GitLab account, and changing the platform of an account.
extension AppControllerTests {
    @Test("a GitLab account is added with its host in lower case, the token as credential, and selected")
    func addGitLabAccount() {
        let controller = makeController()

        let change = controller.addAccount(platform: .gitLab, host: " GitLab.Example.com ", login: "")

        #expect(change == .added(AccountID("added-1")))
        let account = controller.settings.accounts.last
        #expect(account?.platform == "gitlab")
        #expect(account?.host == "gitlab.example.com")
        #expect(account?.credentialSource == .token)
        #expect(controller.selectedAccount == AccountID("added-1"))
        #expect(store.load().settings.accounts.last?.platform == "gitlab")
        #expect(controller.model.accounts.map(\.host) == ["github.com", "gitlab.example.com"])
    }

    @Test("a GitLab host that is empty, has a port or a path is refused")
    func gitLabInvalidHost() {
        let controller = makeController()

        #expect(controller.addAccount(platform: .gitLab, host: "", login: "") == .invalidHost)
        #expect(controller.addAccount(platform: .gitLab, host: "  ", login: "") == .invalidHost)
        #expect(controller.addAccount(platform: .gitLab, host: "gitlab.example.com:8443", login: "") == .invalidHost)
        #expect(controller.addAccount(platform: .gitLab, host: "gitlab.example.com/gitlab", login: "") == .invalidHost)
        #expect(controller.settings.accounts.count == 1)
    }

    @Test("a GitLab login may contain a dot, a GitHub login may not")
    func gitLabLogin() {
        let controller = makeController()

        #expect(controller.addAccount(platform: .gitLab, host: "gitlab.example.com", login: "first.last") != .duplicate)
        #expect(controller.settings.accounts.last?.login == "first.last")
        #expect(controller.addAccount(platform: .gitHub, host: "ghe.example.com", login: "first.last") == .invalidLogin)
        #expect(controller.addAccount(platform: .gitLab, host: "gitlab.example.org", login: "-u") == .invalidLogin)
        #expect(controller.settings.accounts.count == 2)
    }

    @Test("the same host is no duplicate across platforms, the same GitLab host and login is")
    func gitLabDuplicate() {
        let controller = makeController()

        #expect(controller.addAccount(platform: .gitLab, host: "github.com", login: "") == .added(AccountID("added-1")))
        #expect(controller.addAccount(platform: .gitLab, host: "GitHub.com", login: "") == .duplicate)
        #expect(controller.addAccount(platform: .gitLab, host: "github.com", login: "work") != .duplicate)
        #expect(controller.addAccount(platform: .gitLab, host: "github.com", login: "Work") == .duplicate)
        #expect(controller.settings.accounts.count == 3)
    }

    @Test("changing the platform drops the list and makes the token unreachable")
    func platformChange() async {
        var stored = AppSettings()
        stored.accounts = [.default, AppSettings.Account(id: AccountID("work"), host: "git.example.com")]
        store.save(stored)
        let controller = makeController()
        await controller.model.refresh()
        controller.saveToken("placeholder-token-for-test", for: AccountID("work"))
        #expect(controller.model.states[AccountID("work")] != nil)
        let edited = {
            var account = AppSettings.Account(id: AccountID("work"), host: "git.example.com")
            account.platform = "gitlab"
            return account
        }()
        #expect(controller.needsTokenAgain(edited))

        #expect(controller.updateAccount(AccountID("work")) { $0.platform = "gitlab" } == nil)

        #expect(controller.model.states[AccountID("work")] == nil)
        #expect(controller.model.states[.primary] != nil)
        #expect(!controller.hasToken(for: AccountID("work")))
    }
}
