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
    /// True while Settings is open and the draft differs from the saved settings. An edit of a host's case
    /// alone is no difference: hosts are kept in lower case.
    var hasUnsavedSettings: Bool {
        guard var draft = settingsDraft else { return false }
        draft.accounts = draft.accounts.map(\.normalized)
        return draft != settings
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
        }
    }

    /// Applies the draft. False when an account cannot be saved: the draft stays, the accounts pane and that
    /// account are selected, `accountRefusal` holds the reason. True: the draft is gone, the typed token and
    /// the refusal are cleared, and `needsRefresh` says whether the caller should refresh.
    func saveSettings() -> (saved: Bool, needsRefresh: Bool) {
        guard let draft = settingsDraft else { return (false, false) }
        guard acceptsEdits(in: draft) else {
            settingsPane = .accounts
            return (false, false)
        }
        let needsRefresh = apply(draft)
        settingsDraft = nil
        return (true, needsRefresh)
    }

    /// Drops the draft, the typed token and the refusal.
    func discardSettings() {
        settingsDraft = nil
        draftToken = ""
        accountRefusal = nil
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

    /// A typed token can be saved unless it is blank, or the host was edited: it would belong to the old host.
    var canSaveDraftToken: Bool {
        !draftToken.trimmingCharacters(in: .whitespaces).isEmpty && !hostEdited(editedAccount)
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
