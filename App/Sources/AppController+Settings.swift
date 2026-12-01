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

    /// After accounts were added or removed: the draft takes over the applied list and keeps its edits of the
    /// accounts that are still there.
    func keepDraftInStep() {
        guard let draft = settingsDraft else { return }
        settingsDraft?.accounts = accounts(keepingEditsOf: draft.accounts)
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
