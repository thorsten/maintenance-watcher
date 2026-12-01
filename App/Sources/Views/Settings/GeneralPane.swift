import SwiftUI

/// Language, appearance, launch at login, updates and the log.
struct GeneralPane: View {
    let controller: AppController

    private var strings: Strings { controller.strings }
    private var draft: Binding<AppSettings> { controller.draftBinding }

    var body: some View {
        Form {
            SettingsGroup {
                Picker(selection: draft.general.language) {
                    Text(verbatim: strings(.generalLanguageSystem)).tag(AppSettings.Language.system)
                    Text(verbatim: strings(.generalLanguageEn)).tag(AppSettings.Language.en)
                    Text(verbatim: strings(.generalLanguageDe)).tag(AppSettings.Language.de)
                } label: {
                    Text(verbatim: strings(.generalLanguage))
                }
                Picker(selection: draft.general.theme) {
                    Text(verbatim: strings(.generalThemeSystem)).tag(AppSettings.Theme.system)
                    Text(verbatim: strings(.generalThemeLight)).tag(AppSettings.Theme.light)
                    Text(verbatim: strings(.generalThemeDark)).tag(AppSettings.Theme.dark)
                } label: {
                    Text(verbatim: strings(.generalTheme))
                }
            }
            SettingsGroup {
                SettingsRow {
                    Toggle(isOn: draft.general.launchAtLogin) {
                        Text(verbatim: strings(.generalLaunchAtLogin))
                    }
                } hints: {
                    if controller.loginItemFailed {
                        SettingsHint(strings(.generalLaunchAtLoginFailed), symbolName: "exclamationmark.triangle")
                    }
                }
                updates
            }
            SettingsGroup {
                Picker(selection: draft.general.logLevel) {
                    Text(verbatim: strings(.generalLogLevelError)).tag(LogLevel.error)
                    Text(verbatim: strings(.generalLogLevelInfo)).tag(LogLevel.info)
                    Text(verbatim: strings(.generalLogLevelDebug)).tag(LogLevel.debug)
                } label: {
                    Text(verbatim: strings(.generalLogLevel))
                }
            }
        }
        .formStyle(.grouped)
    }

    /// Sparkle keeps this switch itself, so it applies at once and is not part of the draft.
    @ViewBuilder private var updates: some View {
        if controller.updatesAvailable {
            Toggle(
                isOn: Binding(
                    get: { controller.checksForUpdatesAutomatically },
                    set: { controller.setChecksForUpdatesAutomatically($0) }
                )
            ) {
                Text(verbatim: strings(.generalUpdates))
            }
        } else {
            SettingsHint(strings(.generalUpdatesUnavailable))
        }
    }
}

#Preview("General") {
    SettingsPreview(pane: .general)
}
