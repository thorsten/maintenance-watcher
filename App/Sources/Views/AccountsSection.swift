import MaintenanceCore
import SwiftUI

/// The list of accounts in Settings, with add and remove below it. Selecting an account shows its controls
/// further down. Adding and removing apply at once: a removed token cannot come back with the draft, so the
/// draft takes over the applied list and keeps its edits of the remaining accounts.
struct AccountsSection: View {
    let controller: AppController
    @Binding var draft: AppSettings

    @State private var platform = Platform.gitHub
    @State private var host = ""
    @State private var login = ""
    @State private var refusal: AppController.AccountChange?
    /// The removal asks inline, not in an alert: an alert would close the popover.
    @State private var confirmsRemoval: Bool

    init(
        controller: AppController, draft: Binding<AppSettings>, confirmsRemoval: Bool = false,
        platform: Platform = .gitHub
    ) {
        self.controller = controller
        _draft = draft
        _confirmsRemoval = State(initialValue: confirmsRemoval)
        _platform = State(initialValue: platform)
    }

    private var strings: Strings { controller.strings }

    var body: some View {
        Section(strings(.accountsTitle)) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(draft.accounts) { account in
                    row(account)
                }
            }
            removal
            adding
        }
    }

    private func row(_ account: AppSettings.Account) -> some View {
        Button {
            controller.selectedAccount = account.id
            confirmsRemoval = false
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Image(systemName: account.id == controller.selectedAccount ? "checkmark.circle.fill" : "circle")
                    Text(verbatim: account.displayName)
                    Spacer()
                }
                if account.knownPlatform == nil {
                    hint(strings(.accountUnknownPlatform))
                }
            }
            .foregroundStyle(account.knownPlatform == nil ? .secondary : .primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(account.id == controller.selectedAccount ? .isSelected : [])
    }

    @ViewBuilder private var removal: some View {
        if confirmsRemoval, let account = draft.accounts.first(where: { $0.id == controller.selectedAccount }) {
            Text(verbatim: strings(.accountRemoveConfirm, account.displayName))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(role: .destructive) {
                    remove()
                } label: {
                    Text(verbatim: strings(.accountRemove))
                }
                Button {
                    confirmsRemoval = false
                } label: {
                    Text(verbatim: strings(.accountRemoveCancel))
                }
            }
        } else {
            Button {
                confirmsRemoval = true
            } label: {
                Text(verbatim: strings(.accountRemove))
            }
            .disabled(!controller.canRemoveAccounts)
        }
    }

    private var adding: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker(selection: $platform) {
                ForEach(AppSettings.Account.platforms, id: \.self) { platform in
                    Text(verbatim: platform.displayName(strings)).tag(platform)
                }
            } label: {
                Text(verbatim: strings(.accountPlatform))
            }
            HStack {
                textField(strings(.accountHost), text: $host, prompt: platform.hostPrompt(strings))
                textField(strings(.accountLogin), text: $login, prompt: strings(.accountLogin))
                Button {
                    add()
                } label: {
                    Text(verbatim: strings(.accountAdd))
                }
                .disabled(host.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            hint(strings(.accountLoginHint))
            if let key = refusal?.messageKey(for: platform) {
                hint(strings(key), symbolName: "exclamationmark.triangle")
            }
        }
    }

    // MARK: Actions

    private func add() {
        let change = controller.addAccount(platform: platform, host: host, login: login)
        guard case .added = change else {
            refusal = change
            return
        }
        draft.accounts = controller.accounts(keepingEditsOf: draft.accounts)
        host = ""
        login = ""
        refusal = nil
        // The new account is fetched right away.
        Task { await controller.model.refresh() }
    }

    private func remove() {
        controller.removeAccount(controller.selectedAccount)
        draft.accounts = controller.accounts(keepingEditsOf: draft.accounts)
        confirmsRemoval = false
    }

    // MARK: Building blocks

    private func textField(_ label: String, text: Binding<String>, prompt: String) -> some View {
        TextField(text: text, prompt: Text(verbatim: prompt)) {
            Text(verbatim: label)
        }
        .textFieldStyle(.roundedBorder)
        .labelsHidden()
        .autocorrectionDisabled()
    }

    private func hint(_ text: String, symbolName: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let symbolName {
                Image(systemName: symbolName)
            }
            Text(verbatim: text)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Previews

/// The account list for a controller with these settings, as Settings holds it in its draft.
private struct AccountsPreview: View {
    @State private var controller: AppController
    @State private var draft: AppSettings
    private let confirmsRemoval: Bool
    private let platform: Platform

    init(
        accounts: [AppSettings.Account], language: AppSettings.Language = .en, confirmsRemoval: Bool = false,
        platform: Platform = .gitHub
    ) {
        var settings = AppSettings()
        settings.general.language = language
        settings.accounts = accounts
        let controller = AppController.inMemory(adapter: MockAdapter(), settings: settings)
        if let second = accounts.dropFirst().first {
            controller.selectedAccount = second.id
        }
        _controller = State(initialValue: controller)
        _draft = State(initialValue: controller.settings)
        self.confirmsRemoval = confirmsRemoval
        self.platform = platform
    }

    var body: some View {
        AccountsSection(controller: controller, draft: $draft, confirmsRemoval: confirmsRemoval, platform: platform)
            .padding(10)
            .frame(width: PopoverLayout.width)
    }
}

private enum AccountsPreviewData {
    static let two = [
        AppSettings.Account.default,
        AppSettings.Account(id: AccountID("work"), host: "ghe.example.com", login: "work"),
    ]
    static let unknownPlatform = [
        AppSettings.Account.default,
        AppSettings.Account(id: AccountID("azure"), platform: "azure", host: "dev.example.com"),
    ]
}

#Preview("Accounts") {
    AccountsPreview(accounts: AccountsPreviewData.two)
}

#Preview("Accounts, German") {
    AccountsPreview(accounts: AccountsPreviewData.two, language: .de)
}

#Preview("Accounts, remove confirmation") {
    AccountsPreview(accounts: AccountsPreviewData.two, confirmsRemoval: true)
}

#Preview("Account with unknown platform") {
    AccountsPreview(accounts: AccountsPreviewData.unknownPlatform)
}

#Preview("Add account, GitLab") {
    AccountsPreview(accounts: AccountsPreviewData.two, platform: .gitLab)
}
