import MaintenanceCore
import SwiftUI

// The rows the panes of the settings window are built from. They show values and pass edits on; they decide
// nothing.

extension AppController {
    /// The draft, for the panes; the saved settings while none is open. An edit without a draft is dropped.
    var draftBinding: Binding<AppSettings> {
        Binding(
            get: { self.settingsDraft ?? self.settings },
            set: { edited in
                if self.settingsDraft != nil { self.settingsDraft = edited }
            }
        )
    }

    /// The draft of the selected account.
    var selectedAccountBinding: Binding<AppSettings.Account> {
        Binding(
            get: {
                (self.settingsDraft ?? self.settings).accounts.first { $0.id == self.selectedAccount } ?? .default
            },
            set: { edited in self.editSelectedAccount { $0 = edited } }
        )
    }
}

/// A titled group of rows in a grouped form. (`Section` alone names the popover's own group view.)
struct SettingsGroup<Content: View>: View {
    let title: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        if let title {
            SwiftUI.Section {
                content
            } header: {
                Text(verbatim: title)
            }
        } else {
            SwiftUI.Section {
                content
            }
        }
    }
}

/// A row with the hints that explain it underneath, as secondary text.
struct SettingsRow<Control: View, Hints: View>: View {
    @ViewBuilder var control: Control
    @ViewBuilder var hints: Hints

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            control
            hints
        }
    }
}

/// One line of explanation; with a symbol when it warns or informs.
struct SettingsHint: View {
    let text: String
    var symbolName: String?

    init(_ text: String, symbolName: String? = nil) {
        self.text = text
        self.symbolName = symbolName
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let symbolName {
                Image(systemName: symbolName)
            }
            Text(verbatim: text)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Why an account was refused, shown only at the row `field` names.
struct RefusalHint: View {
    let refusal: AppController.AccountChange?
    let field: AppController.AccountChange.Field
    let platform: Platform?
    let strings: Strings

    var body: some View {
        if let refusal, refusal.field == field, let key = refusal.messageKey(for: platform) {
            SettingsHint(strings(key), symbolName: "exclamationmark.triangle")
        }
    }
}

/// A text field with its label on the left.
struct SettingsField: View {
    let label: String
    @Binding var text: String
    var prompt = ""

    var body: some View {
        TextField(text: $text, prompt: Text(verbatim: prompt)) {
            Text(verbatim: label)
        }
        .autocorrectionDisabled()
    }
}

/// A list of names, edited as one name per line, at least five lines high.
struct SettingsListEditor: View {
    let label: String
    @Binding var values: [String]

    private var text: Binding<String> {
        Binding(
            get: { values.joined(separator: "\n") },
            set: { text in
                values = text.split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: label)
            TextEditor(text: text)
                .font(.body.monospaced())
                .frame(minHeight: 100)
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(.background, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                .autocorrectionDisabled()
                .accessibilityLabel(label)
        }
    }
}
