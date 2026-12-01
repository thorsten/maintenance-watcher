import MaintenanceCore
import SwiftUI

// The groups of the Settings panel, in the order of the specification.
extension SettingsScreen {
    /// The selected account. One of a platform this version does not know shows nothing to edit.
    @ViewBuilder var account: some View {
        if selected.wrappedValue.knownPlatform != nil {
            accountControls
        }
    }

    private var accountControls: some View {
        Section(strings(.settingsAccount)) {
            Picker(selection: selected.platform) {
                ForEach(AppSettings.Account.platforms, id: \.self) { platform in
                    Text(verbatim: platform.displayName(strings)).tag(AppSettings.Account.storedName(of: platform))
                }
            } label: {
                Text(verbatim: strings(.accountPlatform))
            }
            field(strings(.accountHost), text: selected.host)
            field(strings(.accountLogin), text: selected.login)
            hint(strings(.accountLoginHint))
            if let key = controller.accountRefusal?.messageKey(for: selected.wrappedValue.knownPlatform) {
                hint(strings(key), symbolName: "exclamationmark.triangle")
            }
            if selected.wrappedValue.usesCLI {
                Picker(selection: selected.credentialSource) {
                    Text(verbatim: strings(.accountSourceAutomatic)).tag(AppSettings.CredentialSource.automatic)
                    Text(verbatim: strings(.accountSourceToken)).tag(AppSettings.CredentialSource.token)
                } label: {
                    Text(verbatim: strings(.accountSource))
                }
                field(strings(.accountGhPath), text: selected.ghPath, prompt: "/opt/homebrew/bin/gh")
            }

            // The token goes straight to the keychain. It is never part of the draft or of settings.json,
            // and it is never shown again. The controller keeps it for the selected account only.
            HStack {
                SecureField(text: Bindable(controller).draftToken, prompt: Text(verbatim: strings(.accountToken))) {
                    Text(verbatim: strings(.accountToken))
                }
                .textFieldStyle(.roundedBorder)
                Button {
                    controller.saveDraftToken()
                } label: {
                    Text(verbatim: strings(.accountTokenSave))
                }
                .disabled(
                    controller.draftToken.trimmingCharacters(in: .whitespaces).isEmpty
                        || controller.hostEdited(selected.wrappedValue))
                if controller.hasToken(for: controller.selectedAccount) {
                    Button {
                        controller.removeToken(for: controller.selectedAccount)
                    } label: {
                        Text(verbatim: strings(.accountTokenRemove))
                    }
                }
            }
            if controller.needsTokenAgain(selected.wrappedValue) {
                hint(strings(.accountTokenNeeded), symbolName: "exclamationmark.triangle")
            } else {
                hint(
                    strings(
                        controller.hasToken(for: controller.selectedAccount) ? .accountTokenStored : .accountTokenNone))
            }
            if controller.tokenSaveFailed {
                hint(strings(.accountTokenFailed), symbolName: "exclamationmark.triangle")
            }
            hint(strings(selected.wrappedValue.usesCLI ? .accountTokenPermissions : .accountTokenHelpGitLab))
            if controller.tokenCanWrite == true {
                hint(strings(.accountWriteHint), symbolName: "info.circle")
            }

            HStack {
                Button {
                    Task { await controller.testConnection(for: controller.selectedAccount) }
                } label: {
                    Text(verbatim: strings(.accountTest))
                }
                .disabled(controller.isTestingConnection || controller.connectionEdited(selected.wrappedValue))
                if controller.isTestingConnection {
                    ProgressView().controlSize(.small)
                }
                switch controller.connection[controller.selectedAccount] {
                case .connected(let login):
                    Label {
                        Text(verbatim: strings(.accountTestOk, login))
                    } icon: {
                        Image(systemName: "checkmark.circle")
                    }
                case .failed(let message):
                    Label {
                        Text(verbatim: strings(.accountTestFailed, message))
                    } icon: {
                        Image(systemName: "xmark.octagon")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                case nil:
                    EmptyView()
                }
            }
            .font(.callout)
        }
    }

    var scope: some View {
        Section(strings(.settingsScope)) {
            HStack {
                Text(verbatim: strings(.scopeOwners))
                Spacer()
                Button {
                    Task { await controller.loadOwners(for: controller.selectedAccount) }
                } label: {
                    Text(verbatim: strings(.scopeOwnersLoad))
                }
                .disabled(controller.isLoadingOwners)
            }
            ForEach(ownerNames, id: \.self) { owner in
                Toggle(isOn: ownerBinding(owner)) {
                    Text(verbatim: owner)
                }
            }
            hint(strings(.scopeOwnersHint))
            lines(strings(selected.wrappedValue.extraRepositoriesKey), selected.scope.extraRepositories)
            lines(strings(.scopeIgnoredRepositories), $draft.scope.ignoredRepositories)
            lines(strings(.scopeIgnoredPackages), $draft.scope.ignoredPackages)
            Toggle(isOn: selected.scope.includeForks) {
                Text(verbatim: strings(.scopeForks))
            }
            Toggle(isOn: selected.scope.includeArchived) {
                Text(verbatim: strings(.scopeArchived))
            }
        }
    }

    /// The discovered owners, plus those that are switched off and were not discovered this time.
    var ownerNames: [String] {
        var names = controller.owners[controller.selectedAccount] ?? []
        for owner in selected.wrappedValue.scope.excludedOwners
        where !names.contains(where: { $0.lowercased() == owner.lowercased() }) {
            names.append(owner)
        }
        return names
    }

    func ownerBinding(_ owner: String) -> Binding<Bool> {
        Binding(
            get: { !selected.wrappedValue.scope.excludedOwners.contains { $0.lowercased() == owner.lowercased() } },
            set: { included in
                selected.wrappedValue.scope.excludedOwners.removeAll { $0.lowercased() == owner.lowercased() }
                if !included {
                    selected.wrappedValue.scope.excludedOwners.append(owner)
                }
            }
        )
    }

    var refresh: some View {
        Section(strings(.settingsRefresh)) {
            Picker(selection: $draft.refresh.intervalMinutes) {
                ForEach(intervals, id: \.self) { minutes in
                    Text(verbatim: strings(.refreshMinutes, minutes)).tag(minutes)
                }
            } label: {
                Text(verbatim: strings(.refreshInterval))
            }
            Toggle(isOn: $draft.refresh.onWake) {
                Text(verbatim: strings(.refreshOnWake))
            }
        }
    }

    /// The offered intervals, plus whatever the file holds.
    var intervals: [Int] {
        Array(Set([1, 2, 5, 10, 15, 30, 60] + [draft.refresh.intervalMinutes])).sorted()
    }

    var notifications: some View {
        Section(strings(.settingsNotifications)) {
            Toggle(isOn: $draft.notifications.securityUpdates) {
                Text(verbatim: strings(.notifySecurity))
            }
            Toggle(isOn: $draft.notifications.ciFailed) {
                Text(verbatim: strings(.notifyCiFailed))
            }
            Toggle(isOn: $draft.notifications.agentPrepared) {
                Text(verbatim: strings(.notifyAgent))
            }
        }
    }

    var agent: some View {
        Section(strings(.settingsAgent)) {
            field(strings(.agentLabel), text: $draft.agent.label)
            field(strings(.agentBranchPrefix), text: $draft.agent.branchPrefix)
        }
    }

    var general: some View {
        Section(strings(.settingsGeneral)) {
            Picker(selection: $draft.general.language) {
                Text(verbatim: strings(.generalLanguageSystem)).tag(AppSettings.Language.system)
                Text(verbatim: strings(.generalLanguageEn)).tag(AppSettings.Language.en)
                Text(verbatim: strings(.generalLanguageDe)).tag(AppSettings.Language.de)
            } label: {
                Text(verbatim: strings(.generalLanguage))
            }
            Picker(selection: $draft.general.theme) {
                Text(verbatim: strings(.generalThemeSystem)).tag(AppSettings.Theme.system)
                Text(verbatim: strings(.generalThemeLight)).tag(AppSettings.Theme.light)
                Text(verbatim: strings(.generalThemeDark)).tag(AppSettings.Theme.dark)
            } label: {
                Text(verbatim: strings(.generalTheme))
            }
            Toggle(isOn: $draft.general.launchAtLogin) {
                Text(verbatim: strings(.generalLaunchAtLogin))
            }
            if controller.loginItemFailed {
                hint(strings(.generalLaunchAtLoginFailed), symbolName: "exclamationmark.triangle")
            }
            // Sparkle keeps this switch itself, so it applies at once and is not part of the draft.
            if controller.updatesAvailable {
                Toggle(
                    isOn: Binding(
                        get: { controller.checksForUpdatesAutomatically },
                        set: { controller.setChecksForUpdatesAutomatically($0) }
                    )
                ) {
                    Text(verbatim: strings(.generalUpdates))
                }
            } else {
                hint(strings(.generalUpdatesUnavailable))
            }
            Picker(selection: $draft.general.logLevel) {
                Text(verbatim: strings(.generalLogLevelError)).tag(LogLevel.error)
                Text(verbatim: strings(.generalLogLevelInfo)).tag(LogLevel.info)
                Text(verbatim: strings(.generalLogLevelDebug)).tag(LogLevel.debug)
            } label: {
                Text(verbatim: strings(.generalLogLevel))
            }
        }
    }
}
