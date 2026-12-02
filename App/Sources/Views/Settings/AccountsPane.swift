import MaintenanceCore
import SwiftUI

/// The accounts on the left, with add and remove under the list; the selected account's form on the right.
/// Adding and removing apply at once: a removed token cannot come back with the draft, so the controller brings
/// the draft in step and keeps its edits of the remaining accounts.
struct AccountsPane: View {
    let controller: AppController

    @State private var addsAccount = false
    @State private var confirmsRemoval: Bool

    init(controller: AppController, confirmsRemoval: Bool = false) {
        self.controller = controller
        _confirmsRemoval = State(initialValue: confirmsRemoval)
    }

    private var strings: Strings { controller.strings }
    private var accounts: [AppSettings.Account] { controller.editedSettings.accounts }
    private var selectedAccount: AppSettings.Account? { accounts.first { $0.id == controller.selectedAccount } }

    private var selection: Binding<AccountID?> {
        Binding(
            get: { controller.selectedAccount },
            set: { id in
                if let id { controller.selectedAccount = id }
            }
        )
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(accounts, selection: selection) { account in
                    row(account).tag(account.id)
                }
                Divider()
                buttons
            }
            .frame(width: 210)
            Divider()
            AccountDetail(controller: controller)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $addsAccount) {
            AddAccountSheet(controller: controller) { addsAccount = false }
        }
        .confirmationDialog(
            Text(verbatim: strings(.accountRemoveConfirm, selectedAccount?.displayName ?? "")),
            isPresented: $confirmsRemoval, titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                controller.removeAccount(controller.selectedAccount)
            } label: {
                Text(verbatim: strings(.accountRemove))
            }
            Button(role: .cancel) {
            } label: {
                Text(verbatim: strings(.actionCancel))
            }
        }
    }

    private func row(_ account: AppSettings.Account) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: account.displayName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let platform = account.knownPlatform {
                    Text(verbatim: platform.displayName(strings))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if account.knownPlatform == nil {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .help(strings(.accountUnknownPlatform))
                    .accessibilityLabel(strings(.accountUnknownPlatform))
            }
        }
        .padding(.vertical, 2)
        .help(account.displayName)
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            Button {
                addsAccount = true
            } label: {
                Image(systemName: "plus")
                    .frame(width: 22, height: 22)
            }
            .help(strings(.accountAdd))
            .accessibilityLabel(strings(.accountAdd))
            Button {
                confirmsRemoval = true
            } label: {
                Image(systemName: "minus")
                    .frame(width: 22, height: 22)
            }
            .disabled(!controller.canRemoveAccounts)
            .help(strings(controller.removeAccountHint ?? .accountRemove))
            .accessibilityLabel(strings(.accountRemove))
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(6)
    }
}

/// Platform, host and login of a new account; the organisation of an Azure DevOps one. The account is added and
/// saved at once, and fetched right away; a refused one stays in the sheet with the reason.
struct AddAccountSheet: View {
    let controller: AppController
    let onClose: () -> Void

    @State private var platform: Platform
    @State private var host: String
    @State private var login: String
    @State private var refusal: AppController.AccountChange?

    init(
        controller: AppController, platform: Platform = .gitHub, host: String = "", login: String = "",
        refusal: AppController.AccountChange? = nil, onClose: @escaping () -> Void
    ) {
        self.controller = controller
        self.onClose = onClose
        _platform = State(initialValue: platform)
        _host = State(initialValue: host)
        _login = State(initialValue: login)
        _refusal = State(initialValue: refusal)
    }

    private var strings: Strings { controller.strings }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                SettingsGroup(strings(.accountAdd)) {
                    Picker(selection: $platform) {
                        ForEach(AppSettings.Account.platforms, id: \.self) { platform in
                            Text(verbatim: platform.displayName(strings)).tag(platform)
                        }
                    } label: {
                        Text(verbatim: strings(.accountPlatform))
                    }
                    if platform.usesOrganization {
                        SettingsRow {
                            SettingsField(
                                label: strings(.accountOrganization), text: $login,
                                prompt: strings(.accountOrganizationPrompt))
                        } hints: {
                            RefusalHint(refusal: refusal, field: .organization, platform: platform, strings: strings)
                        }
                        RefusalHint(refusal: refusal, field: .hostAndLogin, platform: platform, strings: strings)
                    } else {
                        hostAndLogin
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button(role: .cancel) {
                    onClose()
                } label: {
                    Text(verbatim: strings(.actionCancel))
                }
                .keyboardShortcut(.cancelAction)
                Button {
                    add()
                } label: {
                    Text(verbatim: strings(.accountAdd))
                }
                .keyboardShortcut(.defaultAction)
                .disabled((platform.usesOrganization ? login : host).trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        }
        .frame(width: 460)
    }

    @ViewBuilder private var hostAndLogin: some View {
        SettingsRow {
            SettingsField(label: strings(.accountHost), text: $host, prompt: platform.hostPrompt(strings))
        } hints: {
            RefusalHint(refusal: refusal, field: .host, platform: platform, strings: strings)
        }
        SettingsRow {
            SettingsField(label: strings(.accountLogin), text: $login, prompt: strings(.accountLoginPrompt))
        } hints: {
            SettingsHint(strings(.accountLoginHint))
            RefusalHint(refusal: refusal, field: .login, platform: platform, strings: strings)
        }
        RefusalHint(refusal: refusal, field: .hostAndLogin, platform: platform, strings: strings)
    }

    private func add() {
        let change = controller.addAccount(platform: platform, host: host, login: login)
        guard case .added = change else {
            refusal = change
            return
        }
        onClose()
        // The new account is fetched right away.
        Task { await controller.model.refresh() }
    }
}

// MARK: Previews

#Preview("Accounts") {
    SettingsPreview()
}

#Preview("Accounts, German") {
    SettingsPreview(language: .de)
}

#Preview("Accounts, GitLab account selected") {
    SettingsPreview(accounts: PreviewData.withGitLab(), selected: 1)
}

#Preview("Accounts, Azure DevOps account selected") {
    SettingsPreview(accounts: PreviewData.withAzureDevOps(), selected: 2)
}

#Preview("Accounts, unknown platform selected") {
    SettingsPreview(accounts: PreviewData.withUnknownPlatform(), selected: 1)
}

#Preview("Accounts, empty fields and no token") {
    // Host, login and path emptied in the draft; the preview's token store holds nothing.
    SettingsPreview(
        editing: { settings in
            settings.accounts[0].host = ""
            settings.accounts[0].login = ""
            settings.accounts[0].ghPath = ""
        })
}

#Preview("Accounts, stored token") {
    SettingsPreview(tokenStore: PreviewTokenStore())
}

#Preview("Accounts, typed token not saved") {
    // "Save" with a typed token; the preview's token store refuses every token, so the window stays open.
    SettingsPreview(
        prepare: { controller in
            controller.draftToken = "preview-placeholder"
            _ = controller.saveSettings()
        })
}

#Preview("Accounts, refused edit") {
    // The second account edited into the first one, then saved.
    SettingsPreview(
        savingEdit: { settings in
            settings.accounts[1].host = "github.com"
            settings.accounts[1].login = "work"
        })
}

#Preview("Accounts, refused host") {
    SettingsPreview(savingEdit: { $0.accounts[1].host = "ghe.example.com:8443" })
}

#Preview("Accounts, refused login") {
    SettingsPreview(savingEdit: { $0.accounts[1].login = "not a login" })
}

#Preview("Accounts, Azure DevOps, refused organisation") {
    // The organisation edited into an address, then saved.
    SettingsPreview(
        accounts: PreviewData.withAzureDevOps(), selected: 2,
        savingEdit: { $0.accounts[2].login = "https://dev.azure.com/contoso" })
}

#Preview("Accounts, Azure DevOps, token of another organisation") {
    // A stored token, and the organisation edited: the hint says the token stays with the old one.
    SettingsPreview(
        accounts: PreviewData.withAzureDevOps(), selected: 2, tokenStore: PreviewTokenStore(),
        editing: { $0.accounts[2].login = "fabrikam" })
}

#Preview("Accounts, long values") {
    SettingsPreview(
        accounts: [PreviewData.longValues], tokenStore: PreviewTokenStore(),
        prepare: { controller in
            await controller.loadOwners(for: controller.selectedAccount)
            await controller.testConnection(for: controller.selectedAccount)
        })
}

#Preview("Accounts, connection edited") {
    SettingsPreview(tokenStore: PreviewTokenStore(), editing: { $0.accounts[0].host = "ghe2.example.com" })
}

#Preview("Accounts, one account left") {
    SettingsPreview(accounts: Array(PreviewData.twoAccounts().prefix(1)))
}

#Preview("Accounts, remove confirmation") {
    AccountsPane(controller: .settingsPreview(), confirmsRemoval: true)
        .frame(width: 640, height: 600)
}

#Preview("Add account") {
    AddAccountSheet(controller: .settingsPreview()) {}
}

#Preview("Add account, duplicate") {
    AddAccountSheet(controller: .settingsPreview(), host: "github.com", refusal: .duplicate) {}
}

#Preview("Add account, GitLab, refused host") {
    AddAccountSheet(
        controller: .settingsPreview(), platform: .gitLab, host: "gitlab.example.com:8443", refusal: .invalidHost
    ) {}
}

#Preview("Add account, Azure DevOps") {
    AddAccountSheet(controller: .settingsPreview(), platform: .azureDevOps) {}
}

#Preview("Add account, Azure DevOps, refused organisation") {
    AddAccountSheet(
        controller: .settingsPreview(), platform: .azureDevOps, login: "https://dev.azure.com/contoso",
        refusal: .invalidOrganization
    ) {}
}
