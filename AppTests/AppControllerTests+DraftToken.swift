import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// "Save" also stores a token typed for the selected account, so that a pasted token is not lost when the owner
// presses Return. A typed token is an unsaved change.
extension AppControllerTests {
    private var work: AccountID { AccountID("work") }
    private var typed: String { "placeholder-token-for-test" }

    private func makeTokenController() -> AppController {
        var stored = AppSettings()
        stored.accounts = [.default, AppSettings.Account(id: work, host: "ghe.example.com", login: "work")]
        store.save(stored)
        let controller = makeController()
        controller.selectedAccount = work
        controller.beginSettings()
        return controller
    }

    @Test("Save stores a typed token for the selected account and empties the field")
    func saveStoresTypedToken() throws {
        let controller = makeTokenController()
        controller.draftToken = typed

        let result = controller.saveSettings()

        #expect(result.saved)
        #expect(result.needsRefresh)
        #expect(controller.settingsDraft == nil)
        #expect(controller.draftToken.isEmpty)
        #expect(!controller.tokenSaveFailed)
        #expect(controller.hasToken(for: work))
        #expect(!controller.hasToken(for: .primary))
        let account = try #require(controller.settingsAccount(work))
        #expect(tokens.storedToken(for: TokenKey(account)) == typed)
    }

    @Test("Save stores a typed token under the host saved with it")
    func saveStoresTokenUnderNewHost() throws {
        let controller = makeTokenController()
        let before = try #require(controller.settingsAccount(work))
        controller.editSelectedAccount { $0.host = "ghe2.example.com" }
        controller.draftToken = typed

        let result = controller.saveSettings()

        #expect(result.saved)
        #expect(result.needsRefresh)
        let after = try #require(controller.settingsAccount(work))
        #expect(after.host == "ghe2.example.com")
        #expect(tokens.storedToken(for: TokenKey(after)) == typed)
        #expect(tokens.storedToken(for: TokenKey(before)) == nil)
        #expect(controller.hasToken(for: work))
    }

    @Test("a token the store refuses keeps the window open with the token, the hint and a fresh draft")
    func refusedTokenKeepsWindowOpen() {
        let controller = makeTokenController()
        tokens.refusesSaves = true
        controller.settingsDraft?.refresh.intervalMinutes = 30
        controller.draftToken = typed

        let result = controller.saveSettings()

        #expect(!result.saved)
        #expect(controller.settings.refresh.intervalMinutes == 30)
        #expect(store.load().settings.refresh.intervalMinutes == 30)
        #expect(controller.settingsDraft == controller.settings)
        #expect(controller.draftToken == typed)
        #expect(controller.tokenSaveFailed)
        #expect(!controller.hasToken(for: work))
        #expect(controller.selectedAccount == work)
        #expect(controller.settingsCloseBehaviour == .ask)
    }

    @Test("a token the store refuses still lets a saved host change refresh")
    func refusedTokenStillRefreshes() {
        let controller = makeTokenController()
        tokens.refusesSaves = true
        controller.editSelectedAccount { $0.host = "ghe2.example.com" }
        controller.draftToken = typed

        let result = controller.saveSettings()

        #expect(!result.saved)
        #expect(result.needsRefresh)
        #expect(controller.settingsAccount(work)?.host == "ghe2.example.com")
    }

    @Test("a refused draft stores no token")
    func refusedDraftStoresNoToken() {
        let controller = makeTokenController()
        controller.editSelectedAccount { account in
            account.host = "github.com"
            account.login = ""
        }
        controller.draftToken = typed

        let result = controller.saveSettings()

        #expect(!result.saved)
        #expect(controller.accountRefusal == .duplicate)
        #expect(tokens.isEmpty)
        #expect(!controller.hasToken(for: work))
    }

    @Test("a typed token is unsaved until the field is emptied by another account or another pane")
    func typedTokenIsUnsaved() {
        let controller = makeTokenController()
        #expect(!controller.hasUnsavedSettings)

        controller.draftToken = "   "
        #expect(!controller.hasUnsavedSettings)

        controller.draftToken = typed
        #expect(controller.hasUnsavedSettings)
        #expect(controller.settingsCloseBehaviour == .ask)

        controller.selectedAccount = .primary
        #expect(!controller.hasUnsavedSettings)

        controller.draftToken = typed
        controller.settingsPane = .general
        #expect(!controller.hasUnsavedSettings)
        #expect(controller.settingsCloseBehaviour == .close)
    }

    @Test("Save Token stores the token without closing: the draft stays open")
    func saveTokenKeepsDraft() {
        let controller = makeTokenController()
        controller.settingsDraft?.refresh.intervalMinutes = 30
        controller.draftToken = typed

        controller.saveDraftToken()

        #expect(controller.hasToken(for: work))
        #expect(controller.draftToken.isEmpty)
        #expect(controller.settingsDraft?.refresh.intervalMinutes == 30)
        #expect(controller.settings.refresh.intervalMinutes != 30)
    }

    @Test("Save Token reports a refresh is due once the token is stored")
    func saveTokenAsksForRefresh() {
        let controller = makeTokenController()
        controller.draftToken = typed

        #expect(controller.saveDraftToken())
    }

    @Test("Save Token reports no refresh when the store refuses the token")
    func refusedSaveTokenAsksForNoRefresh() {
        let controller = makeTokenController()
        tokens.refusesSaves = true
        controller.draftToken = typed

        #expect(!controller.saveDraftToken())
        #expect(controller.tokenSaveFailed)
    }
}
