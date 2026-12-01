import SwiftUI

/// How a pull request prepared by the owner's maintenance agent is recognised.
struct AgentPane: View {
    let controller: AppController

    private var strings: Strings { controller.strings }
    private var draft: Binding<AppSettings> { controller.draftBinding }

    var body: some View {
        Form {
            SwiftUI.Section {
                SettingsField(label: strings(.agentLabel), text: draft.agent.label)
                SettingsField(label: strings(.agentBranchPrefix), text: draft.agent.branchPrefix)
            } footer: {
                SettingsHint(strings(.agentExplanation))
            }
        }
        .formStyle(.grouped)
    }
}

#Preview("Agent") {
    SettingsPreview(pane: .agent)
}
