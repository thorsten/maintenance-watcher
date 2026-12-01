import MaintenanceCore
import SwiftUI

/// The form of the selected account: how it connects, and what it searches. An account of a platform this
/// version does not know shows one line instead.
struct AccountDetail: View {
    let controller: AppController

    private var strings: Strings { controller.strings }
    private var selected: Binding<AppSettings.Account> { controller.selectedAccountBinding }
    private var account: AppSettings.Account { selected.wrappedValue }

    var body: some View {
        Form {
            if account.knownPlatform == nil {
                SettingsGroup {
                    SettingsHint(strings(.accountUnknownPlatform), symbolName: "exclamationmark.triangle")
                }
            } else {
                connection
                scope
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Connection

    private var connection: some View {
        SettingsGroup(strings(.settingsGroupConnection)) {
            Picker(selection: selected.platform) {
                ForEach(AppSettings.Account.platforms, id: \.self) { platform in
                    Text(verbatim: platform.displayName(strings)).tag(AppSettings.Account.storedName(of: platform))
                }
            } label: {
                Text(verbatim: strings(.accountPlatform))
            }
            SettingsRow {
                SettingsField(label: strings(.accountHost), text: selected.host)
            } hints: {
                refusal(about: .host)
            }
            SettingsRow {
                SettingsField(label: strings(.accountLogin), text: selected.login)
            } hints: {
                SettingsHint(strings(.accountLoginHint))
                refusal(about: .login)
            }
            refusal(about: .hostAndLogin)
            if account.usesCLI {
                Picker(selection: selected.credentialSource) {
                    Text(verbatim: strings(.accountSourceAutomatic)).tag(AppSettings.CredentialSource.automatic)
                    Text(verbatim: strings(.accountSourceToken)).tag(AppSettings.CredentialSource.token)
                } label: {
                    Text(verbatim: strings(.accountSource))
                }
                SettingsField(label: strings(.accountGhPath), text: selected.ghPath, prompt: "/opt/homebrew/bin/gh")
            }
            token
            test
        }
    }

    private func refusal(about field: AppController.AccountChange.Field) -> some View {
        RefusalHint(
            refusal: controller.accountRefusal, field: field, platform: account.knownPlatform, strings: strings)
    }

    /// The token goes straight to the keychain. It is never part of the draft or of settings.json, and it is
    /// never shown again. The controller keeps it for the selected account only.
    private var token: some View {
        SettingsRow {
            SecureField(text: Bindable(controller).draftToken) {
                Text(verbatim: strings(.accountToken))
            }
            HStack {
                Spacer()
                if controller.hasToken(for: controller.selectedAccount) {
                    Button(role: .destructive) {
                        controller.removeToken(for: controller.selectedAccount)
                    } label: {
                        Text(verbatim: strings(.accountTokenRemove))
                    }
                    .buttonStyle(.borderless)
                }
                Button {
                    controller.saveDraftToken()
                } label: {
                    Text(verbatim: strings(.accountTokenSave))
                }
                .disabled(
                    controller.draftToken.trimmingCharacters(in: .whitespaces).isEmpty
                        || controller.hostEdited(account))
            }
        } hints: {
            if controller.needsTokenAgain(account) {
                SettingsHint(strings(.accountTokenNeeded), symbolName: "exclamationmark.triangle")
            } else {
                SettingsHint(
                    strings(
                        controller.hasToken(for: controller.selectedAccount) ? .accountTokenStored : .accountTokenNone))
            }
            if controller.tokenSaveFailed {
                SettingsHint(strings(.accountTokenFailed), symbolName: "exclamationmark.triangle")
            }
            SettingsHint(strings(account.usesCLI ? .accountTokenPermissions : .accountTokenHelpGitLab))
            if controller.tokenCanWrite == true {
                SettingsHint(strings(.accountWriteHint), symbolName: "info.circle")
            }
        }
    }

    private var test: some View {
        SettingsRow {
            HStack {
                Button {
                    Task { await controller.testConnection(for: controller.selectedAccount) }
                } label: {
                    Text(verbatim: strings(.accountTest))
                }
                .disabled(controller.isTestingConnection || controller.connectionEdited(account))
                if controller.isTestingConnection {
                    ProgressView().controlSize(.small)
                }
            }
        } hints: {
            switch controller.connection[controller.selectedAccount] {
            case .connected(let login):
                SettingsHint(strings(.accountTestOk, login), symbolName: "checkmark.circle")
            case .failed(let message):
                SettingsHint(strings(.accountTestFailed, message), symbolName: "xmark.octagon")
                    .textSelection(.enabled)
            case nil:
                EmptyView()
            }
        }
    }

    // MARK: Scope

    private var scope: some View {
        SettingsGroup(strings(.settingsScope)) {
            SettingsRow {
                LabeledContent {
                    Button {
                        Task { await controller.loadOwners(for: controller.selectedAccount) }
                    } label: {
                        Text(verbatim: strings(.scopeOwnersLoad))
                    }
                    .disabled(controller.isLoadingOwners)
                } label: {
                    Text(verbatim: strings(.scopeOwners))
                }
            } hints: {
                SettingsHint(strings(.scopeOwnersHint))
            }
            ForEach(ownerNames, id: \.self) { owner in
                Toggle(isOn: ownerBinding(owner)) {
                    Text(verbatim: owner)
                }
            }
            SettingsListEditor(label: strings(account.extraRepositoriesKey), values: selected.scope.extraRepositories)
            Toggle(isOn: selected.scope.includeForks) {
                Text(verbatim: strings(.scopeForks))
            }
            Toggle(isOn: selected.scope.includeArchived) {
                Text(verbatim: strings(.scopeArchived))
            }
        }
    }

    /// The discovered owners, plus those that are switched off and were not discovered this time.
    private var ownerNames: [String] {
        var names = controller.owners[controller.selectedAccount] ?? []
        for owner in account.scope.excludedOwners
        where !names.contains(where: { $0.lowercased() == owner.lowercased() }) {
            names.append(owner)
        }
        return names
    }

    private func ownerBinding(_ owner: String) -> Binding<Bool> {
        Binding(
            get: { !account.scope.excludedOwners.contains { $0.lowercased() == owner.lowercased() } },
            set: { included in
                selected.wrappedValue.scope.excludedOwners.removeAll { $0.lowercased() == owner.lowercased() }
                if !included {
                    selected.wrappedValue.scope.excludedOwners.append(owner)
                }
            }
        )
    }
}
