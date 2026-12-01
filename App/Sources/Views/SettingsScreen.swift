import MaintenanceCore
import SwiftUI

/// Settings, as a panel inside the popover. Changes are collected in the controller's draft and applied with
/// "Done", so that typing a host or a label does not start a refresh per keystroke.
struct SettingsScreen: View {
    let controller: AppController

    /// The controller's draft; the saved settings while none is open.
    var draft: Binding<AppSettings> {
        Binding(
            get: { controller.settingsDraft ?? controller.settings },
            set: { controller.settingsDraft = $0 }
        )
    }

    var strings: Strings { controller.strings }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: strings(.settingsTitle))
                    .font(.headline)
                Spacer()
                Button {
                    done()
                } label: {
                    Text(verbatim: strings(.actionDone))
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(10)
            Divider()
            if let problem = controller.settingsProblem {
                Label {
                    Text(verbatim: problem.message(strings))
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                Divider()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AccountsSection(controller: controller)
                    account
                    scope
                    refresh
                    notifications
                    agent
                    general
                    DiagnosticsSection(controller: controller)
                }
                .padding(10)
            }
            .frame(maxHeight: PopoverLayout.scrollHeight(screenHeight: controller.screenHeight))
        }
        .onExitCommand { done() }
    }

    /// Applies the draft, returns to the list, and refreshes when the change affects what is fetched. An account
    /// edited into one that cannot be saved is selected instead, with the reason.
    private func done() {
        let result = controller.saveSettings()
        guard result.saved else { return }
        controller.screen = .list
        if result.needsRefresh {
            Task { await controller.model.refresh() }
        }
    }

    // MARK: Building blocks

    /// The draft of the selected account.
    var selected: Binding<AppSettings.Account> {
        Binding(
            get: { draft.wrappedValue.accounts.first { $0.id == controller.selectedAccount } ?? .default },
            set: { edited in controller.editSelectedAccount { $0 = edited } }
        )
    }

    func field(_ label: String, text: Binding<String>, prompt: String = "") -> some View {
        LabeledContent {
            TextField(text: text, prompt: Text(verbatim: prompt)) {
                Text(verbatim: label)
            }
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .autocorrectionDisabled()
        } label: {
            Text(verbatim: label)
        }
    }

    /// A list of names, edited as one name per line.
    func lines(_ label: String, _ values: Binding<[String]>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: label)
                .font(.callout)
            TextEditor(
                text: Binding(
                    get: { values.wrappedValue.joined(separator: "\n") },
                    set: { text in
                        values.wrappedValue = text.split(whereSeparator: \.isNewline)
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                    }
                )
            )
            .font(.callout.monospaced())
            .frame(height: 44)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.quaternary))
            .autocorrectionDisabled()
            .accessibilityLabel(label)
        }
    }

    func hint(_ text: String, symbolName: String? = nil) -> some View {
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
