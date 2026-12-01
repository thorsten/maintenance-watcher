import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// Several accounts in the settings.
extension AppControllerTests {
    private var work: AccountID { AccountID("work") }

    private func storeTwoAccounts() {
        var stored = AppSettings()
        stored.accounts = [.default, AppSettings.Account(id: work, host: "ghe.example.com", login: "work")]
        store.save(stored)
    }

    @Test("two accounts in the settings give two sources")
    func twoAccounts() {
        storeTwoAccounts()

        let controller = makeController()

        #expect(controller.model.accounts.map(\.id) == [.primary, work])
        #expect(controller.model.accounts.map(\.host) == ["github.com", "ghe.example.com"])
        #expect(controller.model.displayName(of: work) == "ghe.example.com (work)")
        #expect(factory.builtAccounts == [.primary, work])
        #expect(controller.selectedAccount == .primary)
    }

    @Test("an account with an unknown platform is not used")
    func unknownPlatform() {
        var stored = AppSettings()
        stored.accounts = [.default, AppSettings.Account(id: work, platform: "gitlab", host: "gitlab.example.com")]
        store.save(stored)

        let controller = makeController()

        #expect(controller.model.accounts.map(\.id) == [.primary])
        #expect(factory.builtAccounts == [.primary])
        #expect(controller.settings.accounts.count == 2)
    }

    @Test("changing one account's host drops only that account's list")
    func hostChangeDropsOneList() async {
        storeTwoAccounts()
        let enterprise = MockData.pullRequests(now: testNow).prefix(2).map { $0.moved(to: "ghe.example.com") }
        factory.adapters[work] = MockAdapter(pullRequests: enterprise)
        let controller = makeController()
        await controller.model.refresh()
        #expect(controller.model.totalCount == 12)

        #expect(controller.update { $0.accounts[1].host = "ghe2.example.com" })

        #expect(controller.model.totalCount == 10)
        #expect(controller.model.states[work] == nil)
        #expect(controller.model.states[.primary] != nil)
        // Only the changed account got a new adapter.
        #expect(factory.builtAccounts == [.primary, work, work])
    }

    @Test("a token is saved for the chosen account only")
    func tokenPerAccount() throws {
        storeTwoAccounts()
        let controller = makeController()

        controller.saveToken("placeholder-token-for-test", for: work)

        #expect(controller.hasToken(for: work))
        #expect(!controller.hasToken(for: .primary))
        let accounts = controller.settings.accounts
        #expect(tokens.token(for: TokenKey(accounts[1])) == "placeholder-token-for-test")
        #expect(tokens.token(for: TokenKey(accounts[0])) == nil)
    }
}

// Adding, removing and editing accounts from Settings.
extension AppControllerTests {
    private var added: AccountID { AccountID("added-1") }

    @Test("adding an account saves it and selects it")
    func addAccount() {
        let controller = makeController()

        let change = controller.addAccount(host: "ghe.example.com", login: "")

        #expect(change == .added(added))
        #expect(controller.settings.accounts.count == 2)
        #expect(controller.selectedAccount == added)
        #expect(store.load().settings.accounts.map(\.id) == [.primary, added])
        // The model knows the account at once, so the refresh that Settings starts fetches it.
        #expect(controller.model.accounts.map(\.id) == [.primary, added])
    }

    @Test("a duplicate account is refused, whatever the case")
    func duplicateAccount() {
        let controller = makeController()
        #expect(controller.addAccount(host: "ghe.example.com", login: "Work") == .added(added))

        #expect(controller.addAccount(host: "GitHub.com", login: "") == .duplicate)
        #expect(controller.addAccount(host: "GHE.example.com", login: "work") == .duplicate)
        #expect(controller.settings.accounts.count == 2)
    }

    @Test("an account with a login that is not one is refused")
    func invalidLogin() {
        let controller = makeController()

        #expect(controller.addAccount(host: "github.com", login: "-u") == .invalidLogin)
        #expect(controller.settings.accounts.count == 1)
    }

    @Test("an account with a host that is not one is refused")
    func invalidHost() {
        let controller = makeController()

        #expect(controller.addAccount(host: "-github.com", login: "work") == .invalidHost)
        #expect(controller.addAccount(host: "", login: "work") == .invalidHost)
        #expect(controller.settings.accounts.count == 1)
    }

    @Test("a second account on the same host needs another login")
    func sameHostOtherLogin() {
        let controller = makeController()

        #expect(controller.addAccount(host: "github.com", login: "work") == .added(added))
        #expect(controller.settings.accounts.map(\.displayName) == ["github.com", "github.com (work)"])
    }

    @Test("removing an account deletes its token and its list")
    func removeAccount() async throws {
        storeTwoAccounts()
        factory.adapters[work] = MockAdapter(
            pullRequests: MockData.pullRequests(now: testNow).prefix(2).map { $0.moved(to: "ghe.example.com") })
        let controller = makeController()
        let workAccount = try #require(controller.settings.accounts.last)
        controller.saveToken("placeholder-token-for-test", for: work)
        await controller.model.refresh()
        controller.selectedAccount = work
        #expect(controller.canRemoveAccounts)
        #expect(controller.model.states[work] != nil)

        #expect(controller.removeAccount(work))

        #expect(tokens.storedToken(for: TokenKey(workAccount)) == nil)
        #expect(controller.model.states[work] == nil)
        #expect(controller.settings.accounts.map(\.id) == [.primary])
        #expect(controller.selectedAccount == .primary)
    }

    @Test("the last account cannot be removed")
    func lastAccount() {
        let controller = makeController()
        controller.saveToken("placeholder-token-for-test", for: .primary)

        #expect(!controller.removeAccount(.primary))
        #expect(!controller.canRemoveAccounts)
        #expect(controller.settings.accounts.map(\.id) == [.primary])
        #expect(controller.hasToken(for: .primary))
    }

    @Test("editing the host makes the token unreachable until it is entered again")
    func editHost() {
        storeTwoAccounts()
        let controller = makeController()
        controller.saveToken("placeholder-token-for-test", for: work)
        #expect(controller.hasToken(for: work))

        #expect(controller.updateAccount(work) { $0.host = "ghe2.example.com" } == nil)

        #expect(!controller.hasToken(for: work))
        #expect(controller.settings.accounts.last?.host == "ghe2.example.com")
        controller.saveToken("placeholder-token-for-test", for: work)
        #expect(controller.hasToken(for: work))
    }

    @Test("editing the login keeps the token")
    func editLogin() {
        storeTwoAccounts()
        let controller = makeController()
        controller.saveToken("placeholder-token-for-test", for: work)

        #expect(controller.updateAccount(work) { $0.login = "other" } == nil)

        #expect(controller.hasToken(for: work))
        #expect(controller.updateAccount(work) { $0.login = "-u" } == .invalidLogin)
        #expect(controller.updateAccount(work) { $0.host = "-x" } == .invalidHost)
        #expect(controller.settings.accounts.last?.login == "other")
    }

    @Test("editing an account into a copy of another one is refused")
    func editIntoDuplicate() {
        storeTwoAccounts()
        let controller = makeController()
        let before = controller.settings

        let change = controller.updateAccount(work) { account in
            account.host = "GitHub.com"
            account.login = ""
        }

        #expect(change == .duplicate)
        #expect(controller.settings == before)
    }

    @Test("Done finds the account edited into one that cannot be saved")
    func draftRefusal() {
        storeTwoAccounts()
        let controller = makeController()
        var draft = controller.settings
        #expect(controller.refusal(in: draft) == nil)

        draft.accounts[1].login = ""
        draft.accounts[1].host = "github.com"

        let refused = controller.refusal(in: draft)
        #expect(refused?.id == work)
        #expect(refused?.change == .duplicate)
    }

    @Test("after an account is added or removed, the draft keeps its edits of the others")
    func draftKeepsEdits() {
        storeTwoAccounts()
        let controller = makeController()
        var draft = controller.settings
        draft.accounts[0].scope.includeForks = true

        controller.removeAccount(work)
        controller.addAccount(host: "ghe2.example.com", login: "")

        let accounts = controller.accounts(keepingEditsOf: draft.accounts)
        #expect(accounts.map(\.id) == [.primary, added])
        #expect(accounts[0].scope.includeForks)
    }
}
