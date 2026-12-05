import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

/// The state of the settings window while it is edited, without the controller around it.
@Suite("Settings editor")
struct SettingsEditorTests {
    private let work = AccountID("work")

    private var saved: AppSettings {
        var settings = AppSettings()
        settings.accounts = [.default, AppSettings.Account(id: work, host: "ghe.example.com", login: "me")]
        return settings
    }

    @Test("begins from the saved settings once and keeps a draft that is open")
    func begins() {
        var editor = SettingsEditor(selectedAccount: .primary)
        #expect(editor.draft == nil)
        #expect(editor.edited(saved: saved) == saved)

        let began = editor.begin(from: saved)
        editor.edit { $0.refresh.intervalMinutes = 30 }
        let beganAgain = editor.begin(from: saved)

        #expect(began)
        #expect(!beganAgain)

        #expect(editor.draft?.refresh.intervalMinutes == 30)
        #expect(editor.edited(saved: saved).refresh.intervalMinutes == 30)
    }

    @Test("an edit without a draft is dropped")
    func editsNeedADraft() {
        var editor = SettingsEditor(selectedAccount: work)

        editor.edit { $0.refresh.intervalMinutes = 30 }
        editor.editSelectedAccount { $0.login = "other" }

        #expect(editor.draft == nil)
    }

    @Test("the selected account is edited in the draft, and read from it")
    func editsTheSelectedAccount() {
        var editor = SettingsEditor(selectedAccount: work)
        editor.begin(from: saved)

        editor.editSelectedAccount { $0.login = "other" }

        #expect(editor.editedAccount(saved: saved).login == "other")
        #expect(editor.draft?.accounts.map(\.login) == ["", "other"])
        #expect(saved.accounts.map(\.login) == ["", "me"])
    }

    @Test("unsaved: a changed draft or a typed token, not blanks and not a host's case")
    func unsaved() {
        var editor = SettingsEditor(selectedAccount: work)
        #expect(!editor.hasUnsaved(saved: saved))

        editor.begin(from: saved)
        #expect(!editor.hasUnsaved(saved: saved))
        editor.editSelectedAccount { $0.host = "GHE.Example.com" }
        #expect(!editor.hasUnsaved(saved: saved))

        editor.token = "  \n"
        #expect(!editor.hasTypedToken)
        #expect(!editor.hasUnsaved(saved: saved))
        editor.token = "typed"
        #expect(editor.hasTypedToken)
        #expect(editor.hasUnsaved(saved: saved))

        editor.token = ""
        editor.edit { $0.refresh.intervalMinutes = 30 }
        #expect(editor.hasUnsaved(saved: saved))
    }

    @Test("the typed token and the refusal belong to the account and the pane they were made for")
    func tokenFollowsSelection() {
        var editor = SettingsEditor(selectedAccount: .primary)
        editor.token = "typed"
        editor.refusal = .duplicate

        // The same account again changes nothing.
        editor.selectedAccount = .primary
        #expect(editor.token == "typed")
        #expect(editor.refusal == .duplicate)

        editor.selectedAccount = work
        #expect(editor.token.isEmpty)
        #expect(editor.refusal == nil)

        editor.token = "typed"
        editor.pane = .accounts
        #expect(editor.token == "typed")
        editor.pane = .general
        #expect(editor.token.isEmpty)
    }

    @Test("discarding drops the draft, the token and the refusal, and keeps the selection")
    func discards() {
        var editor = SettingsEditor(selectedAccount: work)
        editor.begin(from: saved)
        editor.token = "typed"
        editor.refusal = .invalidHost
        editor.pane = .accounts

        editor.discard()

        #expect(editor.draft == nil)
        #expect(editor.token.isEmpty)
        #expect(editor.refusal == nil)
        #expect(editor.selectedAccount == work)
    }
}
