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

    @Test("a GitLab account that is refused is told to save a token, in the popover and the connection test")
    func gitLabAuthText() async throws {
        factory.adapter = MockAdapter.failing(.auth)
        let controller = makeController()
        guard case .added(let lab) = controller.addAccount(platform: .gitLab, host: "gitlab.example.com", login: "")
        else {
            Issue.record("The GitLab account was not added")
            return
        }
        await controller.model.refresh()
        let tokenText = controller.strings(.errorAuthToken)
        let cliText = controller.strings(.errorAuth)

        let lines = controller.model.failures.map { controller.model.failureLine($0) }
        #expect(lines.count == 2)
        #expect(lines.first { $0.hasPrefix("gitlab.example.com:") }?.contains(tokenText) == true)
        #expect(lines.first { $0.hasPrefix("github.com:") }?.contains(cliText) == true)
        #expect(!lines.contains { $0.hasPrefix("gitlab.example.com:") && $0.contains("gh auth login") })

        await controller.testConnection(for: lab)
        #expect(controller.connection[lab] == .failed(tokenText))
        await controller.testConnection(for: .primary)
        #expect(controller.connection[.primary] == .failed(cliText))
    }
}
