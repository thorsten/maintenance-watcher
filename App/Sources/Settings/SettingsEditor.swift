import Foundation
import MaintenanceCore

/// What the settings window holds while it is open: the draft of the settings, the token typed for the selected
/// account, and why the last save was refused.
///
/// A value with the rules that tie these together and no knowledge of what is saved, stored or refreshed; the
/// controller owns one, applies it and keeps everything else.
struct SettingsEditor: Equatable {
    /// The settings being edited; nil while Settings is closed.
    var draft: AppSettings?
    /// The token typed for the selected account. It goes to the token store only, never into the settings.
    var token = ""
    /// Why "Save" refused the edits of the selected account.
    var refusal: AppController.AccountChange?
    /// The account Settings shows and works on. Selecting another one empties the typed token and the refusal:
    /// both belong to the account they were made for.
    var selectedAccount: AccountID {
        didSet {
            if selectedAccount != oldValue {
                token = ""
                refusal = nil
            }
        }
    }
    /// The area of Settings that is shown. The typed token belongs to the accounts pane only.
    var pane = SettingsPane.accounts {
        didSet {
            if pane != .accounts {
                token = ""
            }
        }
    }

    init(selectedAccount: AccountID) {
        self.selectedAccount = selectedAccount
    }

    /// True when the token field holds more than blanks.
    var hasTypedToken: Bool {
        !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// True while a draft differs from the saved settings, or a token is typed: "Save" would store it. An edit of
    /// a host's case alone is no difference: hosts are kept in lower case.
    func hasUnsaved(saved: AppSettings) -> Bool {
        guard var draft else { return false }
        draft.accounts = draft.accounts.map(\.normalized)
        return draft != saved || hasTypedToken
    }

    /// Starts a draft from the saved settings; keeps one that is open. True when a draft was started.
    @discardableResult
    mutating func begin(from saved: AppSettings) -> Bool {
        guard draft == nil else { return false }
        draft = saved
        return true
    }

    /// Drops the draft, the typed token and the refusal.
    mutating func discard() {
        draft = nil
        token = ""
        refusal = nil
    }

    /// Changes the draft; an edit without a draft is dropped.
    mutating func edit(_ change: (inout AppSettings) -> Void) {
        guard var edited = draft else { return }
        change(&edited)
        draft = edited
    }

    /// Changes the selected account in the draft; does nothing without a draft.
    mutating func editSelectedAccount(_ change: (inout AppSettings.Account) -> Void) {
        guard var edited = draft, let index = edited.accounts.firstIndex(where: { $0.id == selectedAccount })
        else { return }
        change(&edited.accounts[index])
        draft = edited
    }

    /// The draft; the saved settings while none is open.
    func edited(saved: AppSettings) -> AppSettings { draft ?? saved }

    /// The selected account as the draft holds it.
    func editedAccount(saved: AppSettings) -> AppSettings.Account {
        edited(saved: saved).accounts.first { $0.id == selectedAccount } ?? .default
    }
}
