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
