import AzureDevOpsAdapter
import Foundation
import MaintenanceCore

// Adding, removing and editing accounts. Each of these is applied and saved at once.
extension AppController {
    /// The outcome of adding or editing an account.
    enum AccountChange: Equatable {
        case added(AccountID)
        case duplicate
        case invalidLogin
        case invalidHost
        case invalidOrganization
    }

    /// More than one account: the last one cannot be removed.
    var canRemoveAccounts: Bool { settings.accounts.count > 1 }

    /// Adds a GitHub account on `host`, selects it, and saves it. The caller starts the refresh that fetches it.
    @discardableResult
    func addAccount(host: String, login: String) -> AccountChange {
        addAccount(platform: .gitHub, host: host, login: login)
    }

    /// Adds an account of `platform` on `host`, selects it, and saves it. A GitLab account has no default host
    /// and takes its token from the keychain only. An Azure DevOps account ignores `host`, which is fixed, takes
    /// the organisation as `login`, and takes its token from the keychain only. The caller starts the refresh that
    /// fetches it.
    @discardableResult
    func addAccount(platform: Platform, host: String, login: String) -> AccountChange {
        guard AppSettings.Account.platforms.contains(platform) else { return .invalidHost }
        var account = AppSettings.Account(
            id: dependencies.makeAccountID(),
            platform: AppSettings.Account.storedName(of: platform),
            host: AppSettings.Account.normalizedHost(host),
            login: login.trimmingCharacters(in: .whitespaces)
        ).normalized
        if !account.usesCLI { account.credentialSource = .token }
        if let refusal = refusal(of: account, among: settings.accounts) { return refusal }
        update { $0.accounts.append(account) }
        selectedAccount = account.id
        return .added(account.id)
    }

    /// Removes the account, its tokens and its list. False for the last account.
    @discardableResult
    func removeAccount(_ id: AccountID) -> Bool {
        guard canRemoveAccounts, settingsAccount(id) != nil else { return false }
        dependencies.tokenStore.delete(account: id)
        // Applying selects the first remaining account when this one was selected.
        update { $0.accounts.removeAll { $0.id == id } }
        return true
    }

    /// Applies an edit to one account; refuses one that would duplicate another account, or whose host or login
    /// is not one. Returns nil when the edit was applied. A new platform or host drops the account's list and
    /// leaves its token behind, so that it has to be entered again; a new login keeps the token.
    @discardableResult
    func updateAccount(_ id: AccountID, _ change: (inout AppSettings.Account) -> Void) -> AccountChange? {
        guard let index = settings.accounts.firstIndex(where: { $0.id == id }) else { return nil }
        var account = settings.accounts[index]
        change(&account)
        account = account.normalized
        if let refusal = refusal(of: account, among: settings.accounts) { return refusal }
        // The edit itself, not the edited account, so that an open draft keeps its own edits of this account.
        update { settings in
            if let edited = settings.accounts.firstIndex(where: { $0.id == id }) {
                change(&settings.accounts[edited])
            }
        }
        return nil
    }

    /// Saves the typed token for the selected account; the field is emptied once the token is stored. True when
    /// the token was stored: the account is to be fetched again with it, so a refresh is due.
    @discardableResult
    func saveDraftToken() -> Bool {
        saveToken(draftToken, for: selectedAccount)
        guard !tokenSaveFailed else { return false }
        draftToken = ""
        return true
    }

    /// False when an account in `draft` was edited into one that cannot be saved: that account is selected,
    /// with the reason. True otherwise, and the refusal is cleared; the typed token is `saveSettings()`'s.
    func acceptsEdits(in draft: AppSettings) -> Bool {
        guard let refused = refusal(in: draft) else {
            accountRefusal = nil
            return true
        }
        selectedAccount = refused.id
        accountRefusal = refused.change
        return false
    }

    /// The first account in `draft` that was edited into one that cannot be saved, with the reason.
    func refusal(in draft: AppSettings) -> (id: AccountID, change: AccountChange)? {
        for account in draft.accounts where settingsAccount(account.id) != account {
            if let change = refusal(of: account, among: draft.accounts) { return (account.id, change) }
        }
        return nil
    }

    /// True when the platform or host of the edited account differs from the saved one: a token saved now would
    /// belong to the old host.
    func hostEdited(_ edited: AppSettings.Account) -> Bool {
        settingsAccount(edited.id).map { TokenKey($0) != TokenKey(edited) } ?? false
    }

    /// True when the edited account no longer reaches its saved token once it is applied.
    func needsTokenAgain(_ edited: AppSettings.Account) -> Bool {
        hostEdited(edited) && hasToken(for: edited.id)
    }

    /// True when the organisation of the edited account differs from the saved one and a token is stored: the
    /// token stays, and the form says so, since it may not be valid for the other organisation.
    func tokenKeptForOtherOrganization(_ edited: AppSettings.Account) -> Bool {
        guard let organization = edited.organization, let saved = settingsAccount(edited.id)?.organization else {
            return false
        }
        return organization != saved && hasToken(for: edited.id)
    }

    /// True when the draft holds an Azure DevOps account: the ignore field then explains its name form.
    var hasAzureDevOpsAccount: Bool {
        editedSettings.accounts.contains { $0.knownPlatform == .azureDevOps }
    }

    /// True when the edited account connects differently from the saved one, so a test would test the old one.
    func connectionEdited(_ edited: AppSettings.Account) -> Bool {
        settingsAccount(edited.id)?.connection != edited.connection
    }

    /// Why `account` cannot be saved among `accounts`; nil when it can. An account is not its own duplicate.
    private func refusal(of edited: AppSettings.Account, among accounts: [AppSettings.Account]) -> AccountChange? {
        let account = edited.normalized
        guard GitHubCLI.isValidHost(account.host) else { return .invalidHost }
        if let organization = account.organization {
            guard AzureDevOpsAdapter.isValidOrganization(organization) else { return .invalidOrganization }
        } else {
            guard account.login.isEmpty || Self.isValidLogin(account.login, of: account) else { return .invalidLogin }
        }
        var others = AppSettings()
        others.accounts = accounts.filter { $0.id != account.id }
        return others.canAdd(account) ? nil : .duplicate
    }

    /// A GitHub login becomes an argument of `gh` and is checked as such. A GitLab login is only a label that
    /// tells accounts on one host apart; it may also contain a dot.
    private static func isValidLogin(_ login: String, of account: AppSettings.Account) -> Bool {
        guard account.knownPlatform == .gitLab else { return GitHubCLI.isValidLogin(login) }
        guard let first = login.first, login.count <= 100, first.isASCII, first.isLetter || first.isNumber else {
            return false
        }
        return login.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }
    }
}
