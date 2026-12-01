import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// The settings draft lives in the controller: one draft for the window, the close question and the tests.
extension AppControllerTests {
    private var second: AccountID { AccountID("work") }

    private func makeSettingsController() -> AppController {
        var stored = AppSettings()
        stored.accounts = [.default, AppSettings.Account(id: second, host: "ghe.example.com", login: "work")]
        store.save(stored)
        return makeController()
    }

    @Test("beginSettings copies the saved settings and keeps an existing draft")
    func beginCopiesAndKeeps() {
        let controller = makeSettingsController()
        #expect(controller.settingsDraft == nil)

        controller.beginSettings()
        #expect(controller.settingsDraft == controller.settings)

        controller.settingsDraft?.refresh.intervalMinutes = 30
        controller.beginSettings()
        #expect(controller.settingsDraft?.refresh.intervalMinutes == 30)
    }

    @Test("unsaved settings: none without a draft, none untouched, some after an edit, none after undoing it")
    func detectsUnsaved() {
        let controller = makeSettingsController()
        #expect(!controller.hasUnsavedSettings)

        controller.beginSettings()
        #expect(!controller.hasUnsavedSettings)

        let saved = controller.settings.refresh.intervalMinutes
        controller.settingsDraft?.refresh.intervalMinutes = saved + 1
        #expect(controller.hasUnsavedSettings)

        controller.settingsDraft?.refresh.intervalMinutes = saved
        #expect(!controller.hasUnsavedSettings)

        controller.discardSettings()
        #expect(!controller.hasUnsavedSettings)
    }

    @Test("saving applies the draft, drops it, and needs no refresh for an interval")
    func savesInterval() {
        let controller = makeSettingsController()
        controller.beginSettings()
        controller.settingsDraft?.refresh.intervalMinutes = 30

        let result = controller.saveSettings()

        #expect(result.saved)
        #expect(!result.needsRefresh)
        #expect(controller.settingsDraft == nil)
        #expect(store.load().settings.refresh.intervalMinutes == 30)
        #expect(controller.settings.refresh.intervalMinutes == 30)
    }

    @Test("saving a changed host needs a refresh")
    func savesHost() {
        let controller = makeSettingsController()
        controller.beginSettings()
        controller.settingsDraft?.accounts[1].host = "ghe2.example.com"

        let result = controller.saveSettings()

        #expect(result.saved)
        #expect(result.needsRefresh)
        #expect(store.load().settings.accounts[1].host == "ghe2.example.com")
    }

    @Test("saving without a draft does nothing")
    func savesNothing() {
        let controller = makeSettingsController()

        let result = controller.saveSettings()

        #expect(!result.saved)
        #expect(!result.needsRefresh)
    }

    @Test(
        "a refused save keeps the draft and shows the account with the reason",
        arguments: [
            (host: "github.com", login: "", change: AppController.AccountChange.duplicate),
            (host: "not a host", login: "work", change: AppController.AccountChange.invalidHost),
        ])
    func refusedSave(host: String, login: String, change: AppController.AccountChange) {
        let controller = makeSettingsController()
        let before = store.load().settings
        controller.beginSettings()
        controller.settingsPane = .general
        controller.settingsDraft?.accounts[1].host = host
        controller.settingsDraft?.accounts[1].login = login
        let edited = controller.settingsDraft

        let result = controller.saveSettings()

        #expect(!result.saved)
        #expect(!result.needsRefresh)
        #expect(store.load().settings == before)
        #expect(controller.settingsDraft == edited)
        #expect(controller.settingsPane == .accounts)
        #expect(controller.selectedAccount == second)
        #expect(controller.accountRefusal == change)
    }

    @Test("discarding drops the draft, the typed token and the refusal")
    func discards() {
        let controller = makeSettingsController()
        let before = store.load().settings
        controller.beginSettings()
        controller.settingsDraft?.refresh.intervalMinutes = 30
        controller.settingsDraft?.accounts[1].host = "github.com"
        controller.settingsDraft?.accounts[1].login = ""
        _ = controller.saveSettings()
        controller.draftToken = "placeholder-token-for-test"
        #expect(controller.accountRefusal != nil)

        controller.discardSettings()

        #expect(controller.settingsDraft == nil)
        #expect(controller.draftToken.isEmpty)
        #expect(controller.accountRefusal == nil)
        #expect(store.load().settings == before)
        #expect(!controller.hasToken(for: second))
    }

    @Test("saving a typed token asks for a refresh: the account can be read now")
    func savingATypedTokenAsksForARefresh() {
        let controller = makeSettingsController()
        controller.beginSettings()
        controller.draftToken = "placeholder-token-for-test"

        let result = controller.saveSettings()

        #expect(result.saved)
        #expect(result.needsRefresh)
        #expect(controller.hasToken(for: .primary))
    }

    @Test("a refused token keeps the refresh decision of the draft")
    func refusedTokenKeepsTheRefreshDecisionOfTheDraft() {
        let controller = makeSettingsController()
        tokens.refusesSaves = true
        controller.beginSettings()
        controller.draftToken = "placeholder-token-for-test"

        let unchanged = controller.saveSettings()
        #expect(!unchanged.saved)
        #expect(!unchanged.needsRefresh)
        #expect(controller.tokenSaveFailed)

        controller.settingsDraft?.accounts[0].host = "ghe3.example.com"
        let changed = controller.saveSettings()
        #expect(!changed.saved)
        #expect(changed.needsRefresh)
    }

    @Test("discarding clears the token failure")
    func discardClearsTheTokenFailure() {
        let controller = makeSettingsController()
        tokens.refusesSaves = true
        controller.beginSettings()
        controller.draftToken = "placeholder-token-for-test"
        _ = controller.saveSettings()
        #expect(controller.tokenSaveFailed)

        controller.discardSettings()
        #expect(!controller.tokenSaveFailed)
    }

    @Test("beginning a new draft clears a token failure left without a draft")
    func beginClearsTheTokenFailure() {
        let controller = makeSettingsController()
        tokens.refusesSaves = true
        controller.saveToken("placeholder-token-for-test", for: .primary)
        #expect(controller.tokenSaveFailed)
        #expect(controller.settingsDraft == nil)

        controller.beginSettings()
        #expect(!controller.tokenSaveFailed)
    }

    @Test("a typed token is dropped by selecting, discarding and leaving the pane; Save stores it, nothing else")
    func typedTokenDoesNotSurvive() {
        let controller = makeSettingsController()
        controller.beginSettings()
        let typed = "placeholder-token-for-test"

        controller.draftToken = typed
        controller.selectedAccount = second
        #expect(controller.draftToken.isEmpty)

        controller.draftToken = typed
        controller.discardSettings()
        #expect(controller.draftToken.isEmpty)

        controller.beginSettings()
        controller.draftToken = typed
        controller.settingsDraft?.refresh.intervalMinutes = 30
        #expect(!controller.hasToken(for: .primary))
        #expect(controller.saveSettings().saved)
        #expect(controller.draftToken.isEmpty)
        #expect(controller.hasToken(for: second))

        controller.beginSettings()
        controller.selectedAccount = .primary
        controller.settingsPane = .accounts
        controller.draftToken = typed
        controller.settingsPane = .refresh
        #expect(controller.draftToken.isEmpty)
        #expect(controller.saveSettings().saved)

        #expect(!controller.hasToken(for: .primary))
    }

    @Test("adding an account keeps the edits of an open draft")
    func addKeepsEdits() {
        let controller = makeSettingsController()
        controller.beginSettings()
        controller.settingsDraft?.refresh.intervalMinutes = 30
        controller.settingsDraft?.accounts[0].login = "changed"

        let change = controller.addAccount(platform: .gitLab, host: "gitlab.example.com", login: "")

        #expect(change == .added(AccountID("added-1")))
        #expect(controller.settingsDraft?.accounts.map(\.id) == [.primary, second, AccountID("added-1")])
        #expect(controller.settingsDraft?.refresh.intervalMinutes == 30)
        #expect(controller.settingsDraft?.accounts[0].login == "changed")
        #expect(controller.hasUnsavedSettings)
    }

    @Test("adding an account to an untouched draft leaves nothing unsaved")
    func addToUntouchedDraft() {
        let controller = makeSettingsController()
        controller.beginSettings()

        controller.addAccount(platform: .gitLab, host: "gitlab.example.com", login: "")

        #expect(controller.settingsDraft?.accounts.count == 3)
        #expect(!controller.hasUnsavedSettings)
    }

    @Test("removing an account keeps the other edits of an open draft")
    func removeKeepsEdits() {
        let controller = makeSettingsController()
        controller.beginSettings()
        controller.settingsDraft?.refresh.intervalMinutes = 30
        controller.settingsDraft?.accounts[0].login = "changed"

        #expect(controller.removeAccount(second))

        #expect(controller.settingsDraft?.accounts.map(\.id) == [.primary])
        #expect(controller.settingsDraft?.refresh.intervalMinutes == 30)
        #expect(controller.settingsDraft?.accounts[0].login == "changed")
        #expect(controller.hasUnsavedSettings)
    }

    @Test("removing from an untouched draft leaves nothing unsaved")
    func removeFromUntouchedDraft() {
        let controller = makeSettingsController()
        controller.beginSettings()

        #expect(controller.removeAccount(second))

        #expect(controller.settingsDraft?.accounts.map(\.id) == [.primary])
        #expect(!controller.hasUnsavedSettings)
    }

    @Test("removing the account with pending edits drops them")
    func removeEditedAccount() {
        let controller = makeSettingsController()
        controller.beginSettings()
        controller.settingsDraft?.accounts[1].login = "changed"

        #expect(controller.removeAccount(second))

        #expect(controller.settingsDraft?.accounts.map(\.id) == [.primary])
        #expect(!controller.hasUnsavedSettings)
    }

    @Test("adding or removing without a draft opens none")
    func noDraftOpened() {
        let controller = makeSettingsController()

        controller.addAccount(platform: .gitLab, host: "gitlab.example.com", login: "")
        controller.removeAccount(second)

        #expect(controller.settingsDraft == nil)
    }

    @Test("editSelectedAccount changes only the selected account of the draft")
    func editsSelected() {
        let controller = makeSettingsController()
        controller.beginSettings()
        controller.selectedAccount = second

        controller.editSelectedAccount { $0.login = "other" }

        #expect(controller.settingsDraft?.accounts[1].login == "other")
        #expect(controller.settingsDraft?.accounts[0] == controller.settings.accounts[0])
        #expect(controller.settings.accounts[1].login == "work")
    }

    @Test("editSelectedAccount does nothing without a draft")
    func editsNothing() {
        let controller = makeSettingsController()

        controller.editSelectedAccount { $0.login = "other" }

        #expect(controller.settingsDraft == nil)
        #expect(controller.settings.accounts[0].login != "other")
    }

    @Test("the window closes without asking while nothing is unsaved, and asks after an edit")
    func closeBehaviour() {
        let controller = makeSettingsController()
        #expect(controller.settingsCloseBehaviour == .close)

        controller.beginSettings()
        #expect(controller.settingsCloseBehaviour == .close)

        controller.settingsDraft?.refresh.intervalMinutes = 30
        #expect(controller.settingsCloseBehaviour == .ask)

        controller.discardSettings()
        #expect(controller.settingsCloseBehaviour == .close)
    }

    @Test("opening Settings calls what the app set, and does nothing before that")
    func opensSettings() {
        let controller = makeSettingsController()
        controller.openSettings()

        var opened = 0
        controller.openSettings = { opened += 1 }
        controller.openSettings()

        #expect(opened == 1)
    }
}
