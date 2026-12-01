import MaintenanceCore
import SwiftUI

/// How a pull request prepared by the owner's maintenance agent is recognised.
struct AgentPane: View {
    let controller: AppController

    private var strings: Strings { controller.strings }
    private var draft: Binding<AppSettings> { controller.draftBinding }

    var body: some View {
        Form {
            SwiftUI.Section {
                SettingsField(
                    label: strings(.agentLabel), text: draft.agent.label,
                    prompt: ClassificationRules.default.agentLabel)
                SettingsField(
                    label: strings(.agentBranchPrefix), text: draft.agent.branchPrefix,
                    prompt: ClassificationRules.default.agentBranchPrefix)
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

#Preview("Agent, empty fields") {
    SettingsPreview(
        pane: .agent,
        editing: { settings in
            settings.agent.label = ""
            settings.agent.branchPrefix = ""
        })
}
