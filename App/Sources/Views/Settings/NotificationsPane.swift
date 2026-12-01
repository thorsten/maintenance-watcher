import SwiftUI

/// Which changes of the list are announced.
struct NotificationsPane: View {
    let controller: AppController

    private var strings: Strings { controller.strings }
    private var draft: Binding<AppSettings> { controller.draftBinding }

    var body: some View {
        Form {
            SettingsGroup {
                Toggle(isOn: draft.notifications.securityUpdates) {
                    Text(verbatim: strings(.notifySecurity))
                }
                Toggle(isOn: draft.notifications.ciFailed) {
                    Text(verbatim: strings(.notifyCiFailed))
                }
                Toggle(isOn: draft.notifications.agentPrepared) {
                    Text(verbatim: strings(.notifyAgent))
                }
            }
        }
        .formStyle(.grouped)
    }
}

#Preview("Notifications") {
    SettingsPreview(pane: .notifications)
}
