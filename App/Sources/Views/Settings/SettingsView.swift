import SwiftUI

/// The settings window's content: the areas in a sidebar, the selected area next to it, and "Cancel" and "Save"
/// below. Changes are collected in the controller's draft; the window decides what "Save" and "Cancel" do. Escape
/// is not "Cancel": the window sends it through its close question.
struct SettingsView: View {
    let controller: AppController
    let onSave: () -> Void
    let onCancel: () -> Void

    init(controller: AppController, onSave: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.controller = controller
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private var strings: Strings { controller.strings }

    private var selection: Binding<SettingsPane?> {
        Binding(
            get: { controller.settingsPane },
            set: { pane in
                if let pane { controller.settingsPane = pane }
            }
        )
    }

    var body: some View {
        // The sidebar is pinned open: without its toggle a sidebar dragged shut could not come back.
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(SettingsPane.allCases, selection: selection) { pane in
                Label {
                    Text(verbatim: pane.title(strings))
                } icon: {
                    Image(systemName: pane.symbolName)
                }
                .tag(pane)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 240)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            VStack(spacing: 0) {
                if let problem = controller.settingsProblem {
                    SettingsProblemLine(problem: problem, strings: strings)
                    Divider()
                }
                pane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                actions
            }
        }
        .frame(minWidth: 860, minHeight: 560)
    }

    @ViewBuilder private var pane: some View {
        switch controller.settingsPane {
        case .accounts: AccountsPane(controller: controller)
        case .refresh: RefreshPane(controller: controller)
        case .notifications: NotificationsPane(controller: controller)
        case .agent: AgentPane(controller: controller)
        case .general: GeneralPane(controller: controller)
        case .diagnostics: DiagnosticsPane(controller: controller)
        }
    }

    private var actions: some View {
        HStack {
            Spacer()
            Button {
                onCancel()
            } label: {
                Text(verbatim: strings(.actionCancel))
            }
            Button {
                onSave()
            } label: {
                Text(verbatim: strings(.actionSave))
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(16)
    }
}

/// Why settings.json cannot be used; shown above every pane while it is so.
struct SettingsProblemLine: View {
    let problem: SettingsStore.Problem
    let strings: Strings

    var body: some View {
        Label {
            Text(verbatim: problem.message(strings))
        } icon: {
            Image(systemName: "exclamationmark.triangle")
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }
}

#Preview("Settings problem line") {
    VStack(spacing: 0) {
        SettingsProblemLine(problem: .newerVersion(3), strings: .english)
        Divider()
        SettingsProblemLine(problem: .unreadable, strings: Strings(language: .de))
    }
    .frame(width: 630)
}
