import Foundation
import MaintenanceCore

// Wording for model values. Display only; decisions stay in the core.

extension UpdatePullRequest {
    /// One line for the row: `symfony/console 7.3.1 → 7.3.2`, `4 packages`, or the title when nothing was parsed.
    func summary(_ strings: Strings) -> String {
        guard let first = updates.first else { return title }
        guard updates.count == 1 else { return strings(.rowPackages, updates.count) }
        return first.summary
    }

    /// The age in the shortest readable form: `40m`, `5h`, `2d`, `3w`, `4mo`.
    func age(now: Date = Date()) -> String {
        let minutes = max(Int(now.timeIntervalSince(createdAt) / 60), 0)
        switch minutes {
        case ..<60: return "\(minutes)m"
        case ..<(48 * 60): return "\(minutes / 60)h"
        case ..<(14 * 24 * 60): return "\(minutes / (24 * 60))d"
        case ..<(9 * 7 * 24 * 60): return "\(minutes / (7 * 24 * 60))w"
        default: return "\(minutes / (30 * 24 * 60))mo"
        }
    }
}

extension AppController.AccountChange {
    /// Why an account was refused; nil when it was added. A host that was refused is explained for the platform.
    func messageKey(for platform: Platform?) -> L10n? {
        switch self {
        case .added: nil
        case .duplicate: .accountDuplicate
        case .invalidLogin: .accountInvalidLogin
        case .invalidHost: platform == .gitLab ? .accountInvalidHostGitLab : .accountInvalidHost
        case .invalidOrganization: .accountInvalidOrganization
        }
    }

    /// The fields of an account form a refusal is about.
    enum Field: Equatable {
        case host
        case login
        case organization
        case hostAndLogin
    }

    /// Where a refusal is shown: under the field it is about, or after both for a duplicate. Nil when added.
    var field: Field? {
        switch self {
        case .added: nil
        case .duplicate: .hostAndLogin
        case .invalidLogin: .login
        case .invalidOrganization: .organization
        case .invalidHost: .host
        }
    }
}

extension AppSettings.Account {
    /// The label of the extra repositories: `owner/name` on GitHub, a full project path on GitLab,
    /// `project/repository` on Azure DevOps.
    var extraRepositoriesKey: L10n {
        switch knownPlatform {
        case .gitLab: .scopeExtraGitLab
        case .azureDevOps: .scopeExtraAzureDevOps
        case .gitHub, nil: .scopeExtra
        }
    }

    /// The label of the owner switches: the owners of GitHub and GitLab, the projects of Azure DevOps.
    var ownersKey: L10n { knownPlatform == .azureDevOps ? .scopeProjects : .scopeOwners }

    /// The help under the token field: the rights `gh` accounts need, or what the platform's token needs.
    var tokenHelpKey: L10n {
        switch knownPlatform {
        case .gitLab: .accountTokenHelpGitLab
        case .azureDevOps: .accountTokenHelpAzureDevOps
        case .gitHub, nil: .accountTokenPermissions
        }
    }
}

extension Platform {
    /// The grey example in an empty host field.
    func hostPrompt(_ strings: Strings) -> String {
        self == .gitLab ? strings(.accountHostPromptGitLab) : "github.com"
    }

    /// The name in the platform picker.
    func displayName(_ strings: Strings) -> String {
        switch self {
        case .gitHub: strings(.platformGitHub)
        case .gitLab: strings(.platformGitLab)
        case .azureDevOps: strings(.platformAzureDevOps)
        }
    }

    /// True when an account is named by its organisation on a fixed host instead of a host and a login.
    var usesOrganization: Bool { self == .azureDevOps }
}

extension SettingsPane {
    /// The name in the sidebar of the settings window.
    func title(_ strings: Strings) -> String {
        switch self {
        case .accounts: strings(.accountsTitle)
        case .refresh: strings(.settingsPaneRefresh)
        case .notifications: strings(.settingsPaneNotifications)
        case .agent: strings(.settingsAgent)
        case .general: strings(.settingsGeneral)
        case .diagnostics: strings(.settingsDiagnostics)
        }
    }

    /// The symbol in front of the name in the sidebar.
    var symbolName: String {
        switch self {
        case .accounts: "person.2"
        case .refresh: "arrow.clockwise"
        case .notifications: "bell"
        case .agent: "wand.and.sparkles"
        case .general: "gearshape"
        case .diagnostics: "stethoscope"
        }
    }
}

extension RepositoryRef {
    /// The title of a group header: the full path, with the host in front when another host has the same path.
    func groupTitle(showsHost: Bool) -> String {
        showsHost ? "\(host)/\(fullName)" : fullName
    }
}

extension AgentInfo {
    /// The wording of the warning on the row; `nil` when the agent reported nothing to warn about.
    var warningKey: L10n? {
        switch result {
        case .needsAttention: .badgeAgentNeedsAttention
        case .failed: .badgeAgentFailed
        case .ready, nil: nil
        }
    }

    /// `45 s`, `7 min`, `1 h 5 min`.
    func durationText(_ strings: Strings) -> String? {
        guard let duration else { return nil }
        let seconds = Int(duration)
        switch seconds {
        case ..<60: return strings(.durationSeconds, seconds)
        case ..<3600: return strings(.durationMinutes, seconds / 60)
        default: return strings(.durationHours, seconds / 3600, seconds % 3600 / 60)
        }
    }

    /// The cost as the agent gave it, in US dollars. Shown, never summed.
    var costText: String? {
        costUSD.map { String(format: "$%.2f", locale: Locale(identifier: "en_US_POSIX"), $0) }
    }

    /// True when the status comment gave something to show under the row.
    var hasDetails: Bool {
        summary != nil || costUSD != nil || duration != nil
    }
}

enum RefreshAge {
    /// How long ago the list was fetched: `just now`, `3 min ago`, `2 h ago`, `4 d ago`.
    static func text(since date: Date, now: Date = Date(), strings: Strings) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        switch minutes {
        case ..<1: return strings(.ageJustNow)
        case ..<60: return strings(.ageMinutes, minutes)
        case ..<(48 * 60): return strings(.ageHours, minutes / 60)
        default: return strings(.ageDays, minutes / (24 * 60))
        }
    }
}

extension AccountsOverview.Failure {
    /// "github.example.com (work): not reachable – list from 09:14", or "… – no list yet". A list from
    /// today shows its clock time, an older one how long ago it is. `usesCLI` words a refused token for the
    /// account (see `AdapterError.message`).
    func line(
        name: String, usesCLI: Bool = true, strings: Strings, now: Date = Date(), timeZone: TimeZone = .current
    ) -> String {
        let message = error.message(strings, usesCLI: usesCLI)
        guard let listFrom else { return strings(.accountFailureNoList, name, message) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let when: String
        if calendar.isDate(listFrom, inSameDayAs: now) {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = "HH:mm"
            when = formatter.string(from: listFrom)
        } else {
            when = RefreshAge.text(since: listFrom, now: now, strings: strings)
        }
        return strings(.accountFailureListFrom, name, message, when)
    }
}

extension PackageUpdate {
    /// `symfony/console 7.3.1 → 7.3.2`
    var summary: String {
        switch (from, to) {
        case (let from?, let to?): "\(name) \(from) → \(to)"
        case (nil, let to?): "\(name) → \(to)"
        default: name
        }
    }
}

extension UpdateType {
    var key: L10n {
        switch self {
        case .major: .typeMajor
        case .minor: .typeMinor
        case .patch: .typePatch
        case .digest: .typeDigest
        case .unknown: .typeUnknown
        }
    }
}

extension Origin {
    var key: L10n {
        switch self {
        case .dependabot: .originDependabot
        case .renovate: .originRenovate
        case .agent: .originAgent
        case .unknown: .originUnknown
        }
    }
}

extension CIStatus {
    var key: L10n {
        switch self {
        case .passing: .ciPassing
        case .failing: .ciFailing
        case .pending: .ciPending
        case .none: .ciNone
        }
    }

    var symbolName: String {
        switch self {
        case .passing: "checkmark.circle"
        case .failing: "xmark.octagon"
        case .pending: "clock"
        case .none: "minus.circle"
        }
    }
}

extension AdapterError {
    /// One clear line for the popover. Never contains a token. An account that cannot use `gh` (`usesCLI` false)
    /// is told to save a token instead of being sent to `gh auth login`.
    func message(_ strings: Strings, usesCLI: Bool = true) -> String {
        switch self {
        case .auth: strings(usesCLI ? .errorAuth : .errorAuthToken)
        case .rateLimited: strings(.errorRateLimited)
        case .network: strings(.errorNetwork)
        case .unexpected(let detail): AdapterError.unexpectedMessage(detail, strings)
        }
    }
}

extension AdapterError {
    /// What the adapter or the platform said, as plain text inside a sentence of the app's language; the sentence
    /// alone when nothing was said.
    fileprivate static func unexpectedMessage(_ detail: String, _ strings: Strings) -> String {
        if detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return strings(.errorUnexpected)
        }
        return strings(.errorUnexpectedDetail, detail)
    }
}

/// A list of names, edited as one name per line.
enum NameLines {
    static func text(of names: [String]) -> String {
        names.joined(separator: "\n")
    }

    /// The names in `text`: one per line, without the spaces around them; blank lines are dropped.
    static func names(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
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

extension AccountInfo {
    /// The name to show for the signed-in account. The login of an Azure DevOps account is the identity's id,
    /// which tells a person nothing, so its display name is shown when there is one.
    func shownName(on platform: Platform?) -> String {
        guard platform == .azureDevOps, let name = displayName?.trimmingCharacters(in: .whitespacesAndNewlines),
            !name.isEmpty
        else { return login }
        return name
    }
}
