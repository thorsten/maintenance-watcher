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
                    ForEach(intervals, id: \.self) { minutes in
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
                SettingsListEditor(
                    label: strings(.scopeIgnoredRepositories), values: draft.scope.ignoredRepositories)
                SettingsListEditor(label: strings(.scopeIgnoredPackages), values: draft.scope.ignoredPackages)
            }
        }
        .formStyle(.grouped)
    }

    /// The offered intervals, plus whatever the file holds.
    private var intervals: [Int] {
        Array(Set([1, 2, 5, 10, 15, 30, 60] + [draft.wrappedValue.refresh.intervalMinutes])).sorted()
    }
}

#Preview("Refresh") {
    SettingsPreview(pane: .refresh)
}
