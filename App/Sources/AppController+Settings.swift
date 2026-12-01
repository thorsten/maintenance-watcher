import Foundation
import MaintenanceCore

/// The areas of Settings, in the order of the sidebar.
enum SettingsPane: String, CaseIterable, Identifiable {
    case accounts, refresh, notifications, agent, general, diagnostics

    var id: String { rawValue }
}

// The settings draft. Changes are collected here and applied together by `saveSettings()`, so that typing a
// host or a label does not start a refresh per keystroke.
extension AppController {
    /// True while Settings is open and the draft differs from the saved settings, or a token is typed: "Save"
    /// would store it. An edit of a host's case alone is no difference: hosts are kept in lower case.
    var hasUnsavedSettings: Bool {
        guard var draft = settingsDraft else { return false }
        draft.accounts = draft.accounts.map(\.normalized)
        return draft != settings || hasTypedToken
    }

    /// True when the token field holds more than blanks.
    var hasTypedToken: Bool {
        !draftToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// What the settings window does when it is asked to close.
    enum SettingsClose: Equatable {
        /// Close, and drop the draft: nothing in it is unsaved.
        case close
        /// Ask whether to save, discard or keep editing.
        case ask
    }

    var settingsCloseBehaviour: SettingsClose { hasUnsavedSettings ? .ask : .close }

    /// Starts a draft from the saved settings; keeps an existing draft.
    func beginSettings() {
        if settingsDraft == nil {
            settingsDraft = settings
            clearTokenFailure()
        }
    }

    /// Applies the draft, then stores a typed token for the selected account under the connection just saved.
    /// `saved` says whether the window may close; `needsRefresh` whether the caller should refresh: the applied
    /// draft needs it, or a token was stored.
    ///
    /// - An account cannot be saved: nothing is applied and no token stored. The draft stays, the accounts pane
    ///   and that account are selected, `accountRefusal` holds the reason.
    /// - The token store refuses the token: the draft is applied, a fresh draft from the saved settings is open,
    ///   the token stays in the field and `tokenSaveFailed` is set. Not saved, so the window stays open;
    ///   `needsRefresh` is what the draft alone asks for.
    /// - Otherwise the draft is gone and the typed token and the refusal are cleared.
    func saveSettings() -> (saved: Bool, needsRefresh: Bool) {
        guard let draft = settingsDraft else { return (false, false) }
        guard acceptsEdits(in: draft) else {
            settingsPane = .accounts
            return (false, false)
        }
        var needsRefresh = apply(draft)
        if hasTypedToken {
            saveToken(draftToken, for: selectedAccount)
            if tokenSaveFailed {
                settingsDraft = settings
                return (false, needsRefresh)
            }
            // The account can be read now.
            needsRefresh = true
        }
        draftToken = ""
        settingsDraft = nil
        return (true, needsRefresh)
    }

    /// Drops the draft, the typed token and the refusal.
    func discardSettings() {
        settingsDraft = nil
        draftToken = ""
        accountRefusal = nil
        clearTokenFailure()
    }

    /// Changes the selected account in the draft; does nothing without a draft.
    func editSelectedAccount(_ change: (inout AppSettings.Account) -> Void) {
        guard var draft = settingsDraft, let index = draft.accounts.firstIndex(where: { $0.id == selectedAccount })
        else { return }
        change(&draft.accounts[index])
        settingsDraft = draft
    }

    // MARK: What the panes show and change

    /// The draft; the saved settings while none is open.
    var editedSettings: AppSettings { settingsDraft ?? settings }

    /// Changes the draft; an edit without a draft is dropped.
    func editDraft(_ change: (inout AppSettings) -> Void) {
        guard var draft = settingsDraft else { return }
        change(&draft)
        settingsDraft = draft
    }

    /// The selected account as the draft holds it.
    var editedAccount: AppSettings.Account {
        editedSettings.accounts.first { $0.id == selectedAccount } ?? .default
    }

    /// The owners of the selected account to show a switch for: the discovered ones, plus those that are switched
    /// off and were not discovered this time. Names are compared without case.
    var ownerNames: [String] {
        var names = owners[selectedAccount] ?? []
        for owner in editedAccount.scope.excludedOwners
        where !names.contains(where: { $0.lowercased() == owner.lowercased() }) {
            names.append(owner)
        }
        return names
    }

    /// False when the draft switches this owner of the selected account off.
    func isOwnerIncluded(_ owner: String) -> Bool {
        !editedAccount.scope.excludedOwners.contains { $0.lowercased() == owner.lowercased() }
    }

    /// Switches an owner of the selected account on or off in the draft.
    func setOwner(_ owner: String, included: Bool) {
        editSelectedAccount { account in
            account.scope.excludedOwners.removeAll { $0.lowercased() == owner.lowercased() }
            if !included {
                account.scope.excludedOwners.append(owner)
            }
        }
    }

    /// The refresh intervals offered, in minutes, plus whatever the draft holds.
    var refreshIntervals: [Int] {
        Array(Set([1, 2, 5, 10, 15, 30, 60, editedSettings.refresh.intervalMinutes])).sorted()
    }

    /// The checks use the applied settings, so they wait while the draft's name switch differs from them.
    var canRunDiagnostics: Bool {
        !isRunningDiagnostics
            && editedSettings.general.diagnosticsIncludeNames == settings.general.diagnosticsIncludeNames
    }

    /// Why "Run Diagnostics" is off while the draft's name switch differs from the applied one; nil otherwise.
    /// A running check is no reason to explain: its own button says so.
    var diagnosticsHint: L10n? {
        editedSettings.general.diagnosticsIncludeNames == settings.general.diagnosticsIncludeNames
            ? nil : .diagNeedsSave
    }

    /// Why "Test Connection" is off for the selected account while its edited connection is not saved.
    var connectionTestHint: L10n? {
        connectionEdited(editedAccount) ? .accountTestNeedsSave : nil
    }

    /// Why the remove button is off: one account is left.
    var removeAccountHint: L10n? {
        canRemoveAccounts ? nil : .accountRemoveLastOne
    }

    /// "Save Token" can store a typed token unless it is blank, or the host was edited: it would belong to the
    /// old host. "Save" stores it under the new one.
    var canSaveDraftToken: Bool {
        hasTypedToken && !hostEdited(editedAccount)
    }

    // MARK: Filter and ignore list

    func setFilter(_ filter: ListFilter) {
        update { $0.filters = filter }
    }

    func ignoreRepository(of pullRequest: UpdatePullRequest) {
        let name = pullRequest.repository.fullName
        update { settings in
            if !settings.scope.ignoredRepositories.contains(where: { $0.lowercased() == name.lowercased() }) {
                settings.scope.ignoredRepositories.append(name)
            }
        }
    }

    func ignorePackage(_ name: String) {
        update { settings in
            if !settings.scope.ignoredPackages.contains(name) {
                settings.scope.ignoredPackages.append(name)
            }
        }
    }
}
