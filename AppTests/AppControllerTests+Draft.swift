import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// The token typed in Settings and the reason "Done" refused an edit belong to the selected account.
extension AppControllerTests {
    private var work: AccountID { AccountID("work") }

    private func makeTwoAccountController() -> AppController {
        var stored = AppSettings()
        stored.accounts = [.default, AppSettings.Account(id: work, host: "ghe.example.com", login: "work")]
        store.save(stored)
        return makeController()
    }

    @Test("a token typed for one account is not kept when another is selected")
    func tokenStaysWithAccount() {
        let controller = makeTwoAccountController()
        controller.draftToken = "placeholder-token-for-test"

        controller.selectedAccount = work
        controller.saveDraftToken()

        #expect(controller.draftToken.isEmpty)
        #expect(!controller.hasToken(for: work))
        #expect(!controller.hasToken(for: .primary))
    }

    @Test("a saved token is not kept in the field")
    func savedTokenCleared() {
        let controller = makeTwoAccountController()
        controller.selectedAccount = work
        controller.draftToken = "placeholder-token-for-test"

        controller.saveDraftToken()

        #expect(controller.draftToken.isEmpty)
        #expect(controller.hasToken(for: work))
        #expect(!controller.hasToken(for: .primary))
    }

    @Test("selecting another account clears the refusal")
    func refusalStaysWithAccount() {
        let controller = makeTwoAccountController()
        var draft = controller.settings
        draft.accounts[1].host = "github.com"
        draft.accounts[1].login = ""

        #expect(!controller.acceptsEdits(in: draft))
        #expect(controller.selectedAccount == work)
        #expect(controller.accountRefusal == .duplicate)

        controller.selectedAccount = .primary

        #expect(controller.accountRefusal == nil)
    }

    @Test("a refused Done that selects another account clears the typed token")
    func refusedDoneClearsToken() {
        let controller = makeTwoAccountController()
        controller.draftToken = "placeholder-token-for-test"
        var draft = controller.settings
        draft.accounts[1].login = "-u"

        #expect(!controller.acceptsEdits(in: draft))

        #expect(controller.selectedAccount == work)
        #expect(controller.draftToken.isEmpty)
        #expect(controller.accountRefusal == .invalidLogin)
    }

    @Test("adding an account clears the typed token")
    func addClearsToken() {
        let controller = makeController()
        controller.draftToken = "placeholder-token-for-test"

        #expect(controller.addAccount(host: "ghe.example.com", login: "") == .added(AccountID("added-1")))

        #expect(controller.draftToken.isEmpty)
    }

    @Test("removing an account clears the typed token")
    func removeClearsToken() {
        let controller = makeTwoAccountController()
        controller.selectedAccount = work
        controller.draftToken = "placeholder-token-for-test"

        #expect(controller.removeAccount(work))

        #expect(controller.selectedAccount == .primary)
        #expect(controller.draftToken.isEmpty)
    }
}
