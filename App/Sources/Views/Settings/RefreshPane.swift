import SwiftUI

/// When the list is fetched, and what it leaves out on every account.
struct RefreshPane: View {
    let controller: AppController

    private var strings: Strings { controller.strings }
    private var draft: Binding<AppSettings> { controller.draftBinding }

    var body: some View {
        Form {
            SettingsGroup(strings(.settingsGroupSchedule)) {
                Picker(selection: draft.refresh.intervalMinutes) {
                    ForEach(controller.refreshIntervals, id: \.self) { minutes in
                        Text(verbatim: strings(.refreshMinutes, minutes)).tag(minutes)
                    }
                } label: {
                    Text(verbatim: strings(.refreshInterval))
                }
                Toggle(isOn: draft.refresh.onWake) {
                    Text(verbatim: strings(.refreshOnWake))
                }
            }
            SettingsGroup(strings(.settingsGroupHidden)) {
                SettingsRow {
                    SettingsListEditor(
                        label: strings(.scopeIgnoredRepositories), values: draft.scope.ignoredRepositories)
                } hints: {
                    if controller.hasAzureDevOpsAccount {
                        SettingsHint(strings(.ignoreHelpAzureDevOps))
                    }
                }
                SettingsListEditor(label: strings(.scopeIgnoredPackages), values: draft.scope.ignoredPackages)
            }
        }
        .formStyle(.grouped)
    }
}

#Preview("Refresh") {
    SettingsPreview(pane: .refresh)
}

#Preview("Refresh, with an Azure DevOps account") {
    SettingsPreview(accounts: PreviewData.withAzureDevOps(), pane: .refresh)
}
