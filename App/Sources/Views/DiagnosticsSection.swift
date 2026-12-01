import SwiftUI

/// A titled group of settings.
struct Section<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title)
                .font(.subheadline.weight(.semibold))
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Why do no pull requests show up?": the checks, each with pass or fail and one line.
struct DiagnosticsSection: View {
    let controller: AppController

    /// The switch of the controller's draft; the saved value while none is open.
    private var includeNames: Binding<Bool> {
        Binding(
            get: { (controller.settingsDraft ?? controller.settings).general.diagnosticsIncludeNames },
            set: { controller.settingsDraft?.general.diagnosticsIncludeNames = $0 }
        )
    }

    var body: some View {
        let strings = controller.strings
        Section(strings(.settingsDiagnostics)) {
            Toggle(isOn: includeNames) {
                Text(verbatim: strings(.diagNames))
            }
            HStack {
                Button {
                    Task { await controller.runDiagnostics() }
                } label: {
                    Text(verbatim: strings(controller.isRunningDiagnostics ? .diagRunning : .diagRun))
                }
                // The checks use the applied settings, not the draft.
                .disabled(
                    controller.isRunningDiagnostics
                        || includeNames.wrappedValue != controller.settings.general.diagnosticsIncludeNames)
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
            if let report = controller.report {
                ForEach(report.accounts) { block in
                    Text(verbatim: block.title)
                        .font(.callout.weight(.semibold))
                    checks(block.checks, strings: strings)
                }
                checks(report.general, strings: strings)
            }
        }
    }

    private func checks(_ checks: [DiagnosticCheck], strings: Strings) -> some View {
        ForEach(checks) { check in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: check.result.symbolName)
                    .accessibilityLabel(strings(check.result.key))
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: check.title)
                        .font(.callout.weight(.medium))
                    Text(verbatim: check.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

extension DiagnosticCheck.Result {
    /// A shape per result; never colour alone.
    var symbolName: String {
        switch self {
        case .pass: "checkmark.circle"
        case .fail: "xmark.octagon"
        case .info: "info.circle"
        }
    }

    var key: L10n {
        switch self {
        case .pass: .diagPass
        case .fail: .diagFail
        case .info: .diagInfo
        }
    }
}

// MARK: Previews

/// The checks of two accounts, run against the mock adapters as the button would.
private struct DiagnosticsPreview: View {
    @State private var controller: AppController

    init(
        includeNames: Bool, language: AppSettings.Language = .en,
        accounts: [PreviewAccount] = PreviewData.twoAccounts(), tokenStore: any TokenStoring = NoTokenStore()
    ) {
        var settings = AppSettings()
        settings.general.language = language
        settings.general.diagnosticsIncludeNames = includeNames
        let controller = AppController.inMemory(accounts: accounts, settings: settings, tokenStore: tokenStore)
        controller.beginSettings()
        _controller = State(initialValue: controller)
    }

    var body: some View {
        DiagnosticsSection(controller: controller)
            .padding(10)
            .frame(width: PopoverLayout.width)
            .task { await controller.runDiagnostics() }
    }
}

#Preview("Diagnostics, two accounts") {
    DiagnosticsPreview(includeNames: true)
}

#Preview("Diagnostics, two accounts, without names") {
    DiagnosticsPreview(includeNames: false)
}

#Preview("Diagnostics, two accounts, German") {
    DiagnosticsPreview(includeNames: false, language: .de)
}

#Preview("Diagnostics, GitLab account") {
    DiagnosticsPreview(includeNames: true, accounts: [PreviewData.gitLab], tokenStore: PreviewTokenStore())
}
