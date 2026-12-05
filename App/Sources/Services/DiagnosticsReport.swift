import Foundation
import MaintenanceCore

/// One line of the Diagnostics pane: what was checked, whether it passed, and one line of explanation.
struct DiagnosticCheck: Equatable, Identifiable, Sendable {
    enum Result: Equatable, Sendable {
        case pass, fail
        /// Information without a verdict.
        case info
    }

    var title: String
    var result: Result
    var detail: String

    var id: String { title }
}

/// The answer to "why do no pull requests show up?" (specification, "Diagnostics").
///
/// One block per account in use, then the checks that concern the whole app. It never contains a token or a
/// pull request body. Host, login, owner and repository names appear only when the owner opted in.
struct DiagnosticsReport: Equatable {
    struct AccountBlock: Equatable, Identifiable, Sendable {
        var id: AccountID
        /// The display name, or "Account 2" without names.
        var title: String
        var checks: [DiagnosticCheck]
        /// Whether the account's token can write, as the refresh of this run reported it; nil when it did not say.
        var tokenCanWrite: Bool?
    }

    var accounts: [AccountBlock]
    /// Settings file and updates: once, not per account.
    var general: [DiagnosticCheck]

    /// The report as plain text, for copying into an issue.
    func text(_ strings: Strings) -> String {
        let blocks = accounts.map { ([$0.title] + lines($0.checks, strings)).joined(separator: "\n") }
        return (blocks + [lines(general, strings).joined(separator: "\n")]).joined(separator: "\n\n")
    }

    private func lines(_ checks: [DiagnosticCheck], _ strings: Strings) -> [String] {
        checks.map { check in
            let mark: String
            switch check.result {
            case .pass: mark = strings(.diagPass)
            case .fail: mark = strings(.diagFail)
            case .info: mark = strings(.diagInfo)
            }
            return "[\(mark)] \(check.title): \(check.detail)"
        }
    }
}

/// The checks that do not belong to an account.
struct GeneralChecks: Sendable {
    var settingsProblem: SettingsStore.Problem?
    /// How many entries of the account list in the settings file were left out when it was read.
    var ignoredAccountEntries = 0
    /// Whether the automatic update check is on; `nil` when this build has no updater.
    var updates: Bool?
    var strings: Strings

    func checks() -> [DiagnosticCheck] {
        [settingsCheck(), updatesCheck()]
    }

    private func updatesCheck() -> DiagnosticCheck {
        let detail: L10n
        switch updates {
        case true?: detail = .diagUpdatesOn
        case false?: detail = .diagUpdatesOff
        case nil: detail = .diagUpdatesUnavailable
        }
        return DiagnosticCheck(title: strings(.diagUpdates), result: .info, detail: strings(detail))
    }

    private func settingsCheck() -> DiagnosticCheck {
        let title = strings(.diagSettingsFile)
        switch settingsProblem {
        case nil where ignoredAccountEntries > 0:
            return DiagnosticCheck(
                title: title, result: .fail, detail: strings(.settingsEntriesIgnored, ignoredAccountEntries))
        case nil: return DiagnosticCheck(title: title, result: .pass, detail: strings(.diagSettingsFileOk))
        case .unreadable:
            return DiagnosticCheck(title: title, result: .fail, detail: strings(.settingsProblemUnreadable))
        case .newerVersion(let version):
            return DiagnosticCheck(title: title, result: .fail, detail: strings(.settingsProblemNewer, version))
        }
    }
}
