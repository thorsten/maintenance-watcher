import MaintenanceCore
import SwiftUI

/// "Why do no pull requests show up?": the checks of every account, each with pass or fail and one line, in the
/// full width. The report scrolls inside the pane.
struct DiagnosticsPane: View {
    let controller: AppController

    private var strings: Strings { controller.strings }

    /// The switch of the draft; it takes effect once saved.
    private var includeNames: Binding<Bool> { controller.draftBinding.general.diagnosticsIncludeNames }

    var body: some View {
        Form {
            SettingsGroup {
                Toggle(isOn: includeNames) {
                    Text(verbatim: strings(.diagNames))
                }
                SettingsRow {
                    HStack {
                        Button {
                            Task { await controller.runDiagnostics() }
                        } label: {
                            Text(verbatim: strings(controller.isRunningDiagnostics ? .diagRunning : .diagRun))
                        }
                        .disabled(!controller.canRunDiagnostics)
                        if controller.isRunningDiagnostics {
                            ProgressView().controlSize(.small)
                        }
                        Spacer()
                        if controller.report != nil {
                            Button {
                                controller.copyDiagnostics()
                            } label: {
                                Text(verbatim: strings(.diagCopy))
                            }
                        }
                    }
                } hints: {
                    if let hint = controller.diagnosticsHint {
                        SettingsHint(strings(hint))
                    }
                }
            }
            if let report = controller.report {
                ForEach(report.accounts) { block in
                    SettingsGroup(block.title) {
                        checks(block.checks)
                    }
                }
                SettingsGroup {
                    checks(report.general)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func checks(_ checks: [DiagnosticCheck]) -> some View {
        ForEach(checks) { check in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: check.result.symbolName)
                    .accessibilityLabel(strings(check.result.key))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: check.title)
                        .fontWeight(.medium)
                    Text(verbatim: check.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

#Preview("Diagnostics, GitHub and GitLab") {
    SettingsPreview(
        accounts: PreviewData.withGitLab(), pane: .diagnostics, tokenStore: PreviewTokenStore(),
        prepare: { await $0.runDiagnostics() })
}

#Preview("Diagnostics, three platforms") {
    SettingsPreview(
        accounts: PreviewData.withAzureDevOps(), pane: .diagnostics, tokenStore: PreviewTokenStore(),
        prepare: { await $0.runDiagnostics() })
}

#Preview("Diagnostics, German") {
    SettingsPreview(language: .de, pane: .diagnostics, prepare: { await $0.runDiagnostics() })
}

#Preview("Diagnostics, not run") {
    SettingsPreview(pane: .diagnostics)
}

#Preview("Diagnostics, names switch changed") {
    SettingsPreview(pane: .diagnostics, editing: { $0.general.diagnosticsIncludeNames.toggle() })
}
