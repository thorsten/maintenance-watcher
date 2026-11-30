import Foundation
import MaintenanceCore

/// Everything the owner can set, as it is stored in `settings.json`. The token is not part of it.
///
/// Decoding is forgiving: a missing key or a value this version does not know gets its default, so a
/// file edited by hand or written by another version still loads.
struct AppSettings: Codable, Equatable {
    static let currentSchemaVersion = 1

    var account = Account()
    var scope = ScopeSettings()
    var refresh = Refresh()
    var notifications = Notifications()
    var agent = Agent()
    var general = General()
    var filters = ListFilter.none

    enum CredentialSource: String, Codable, CaseIterable {
        /// The GitHub CLI first, then the own token.
        case automatic
        /// Only the token from the keychain.
        case token
    }

    enum Language: String, Codable, CaseIterable {
        case system, en, de
    }

    enum Theme: String, Codable, CaseIterable {
        case system, light, dark
    }

    struct Account: Codable, Equatable {
        var host = "github.com"
        var credentialSource = CredentialSource.automatic
        /// Where `gh` is, when it is not at a Homebrew location.
        var ghPath = ""
    }

    struct ScopeSettings: Codable, Equatable {
        /// Owners that are switched off.
        var excludedOwners: [String] = []
        /// Single repositories as `owner/name`.
        var extraRepositories: [String] = []
        var ignoredRepositories: [String] = []
        var ignoredPackages: [String] = []
        var includeForks = false
        var includeArchived = false
    }

    struct Refresh: Codable, Equatable {
        var intervalMinutes = 5
        var onWake = true
    }

    struct Notifications: Codable, Equatable {
        var securityUpdates = true
        var ciFailed = true
        var agentPrepared = true
    }

    struct Agent: Codable, Equatable {
        var label = "maintenance-agent"
        var branchPrefix = "maintenance/"
    }

    struct General: Codable, Equatable {
        var language = Language.system
        var theme = Theme.system
        var launchAtLogin = false
        var logLevel = LogLevel.info
        /// Diagnostics may name owners and repositories only when this is on.
        var diagnosticsIncludeNames = false
    }
}

// MARK: What the rest of the app derives from the settings

extension AppSettings {
    var refreshInterval: TimeInterval {
        RefreshPolicy.interval(TimeInterval(refresh.intervalMinutes) * 60)
    }

    var classificationRules: ClassificationRules {
        ClassificationRules(agentLabel: agent.label, agentBranchPrefix: agent.branchPrefix)
    }

    var ignoreList: IgnoreList {
        IgnoreList(repositories: scope.ignoredRepositories, packages: scope.ignoredPackages)
    }

    var enabledNotificationKinds: Set<NotificationEvent.Kind> {
        var kinds: Set<NotificationEvent.Kind> = []
        if notifications.securityUpdates { kinds.insert(.securityUpdate) }
        if notifications.ciFailed { kinds.insert(.ciFailed) }
        if notifications.agentPrepared { kinds.insert(.agentPrepared) }
        return kinds
    }

    /// The scope a refresh uses. Entries that are not `owner/name` are left out.
    var adapterScope: Scope {
        let host = account.host
        let extras = scope.extraRepositories.compactMap { entry -> RepositoryRef? in
            let parts = entry.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty,
                let url = URL(string: "https://\(host)/\(parts[0])/\(parts[1])")
            else { return nil }
            return RepositoryRef(host: host, owner: parts[0], name: parts[1], webURL: url)
        }
        return Scope(
            excludedOwners: scope.excludedOwners,
            extraRepositories: extras,
            includeForks: scope.includeForks,
            includeArchived: scope.includeArchived
        )
    }
}

// MARK: Coding

extension KeyedDecodingContainer {
    /// The value for `key`, or `fallback` when the key is missing or holds something this version cannot read.
    fileprivate func value<Value: Decodable>(_ key: Key, or fallback: Value) -> Value {
        (try? decodeIfPresent(Value.self, forKey: key)) ?? fallback
    }
}

extension AppSettings {
    enum CodingKeys: String, CodingKey {
        case account, scope, refresh, notifications, agent, general, filters
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        account = container.value(.account, or: Account())
        scope = container.value(.scope, or: ScopeSettings())
        refresh = container.value(.refresh, or: Refresh())
        notifications = container.value(.notifications, or: Notifications())
        agent = container.value(.agent, or: Agent())
        general = container.value(.general, or: General())
        filters = container.value(.filters, or: StoredFilter()).filter
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(account, forKey: .account)
        try container.encode(scope, forKey: .scope)
        try container.encode(refresh, forKey: .refresh)
        try container.encode(notifications, forKey: .notifications)
        try container.encode(agent, forKey: .agent)
        try container.encode(general, forKey: .general)
        try container.encode(StoredFilter(filters), forKey: .filters)
    }
}

extension AppSettings.Account {
    enum CodingKeys: String, CodingKey {
        case host
        case credentialSource = "credential_source"
        case ghPath = "gh_path"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings.Account()
        let host = container.value(.host, or: defaults.host).trimmingCharacters(in: .whitespaces)
        self.host = host.isEmpty ? defaults.host : host
        credentialSource = container.value(.credentialSource, or: defaults.credentialSource)
        ghPath = container.value(.ghPath, or: defaults.ghPath)
    }
}

extension AppSettings.ScopeSettings {
    enum CodingKeys: String, CodingKey {
        case excludedOwners = "excluded_owners"
        case extraRepositories = "extra_repositories"
        case ignoredRepositories = "ignored_repositories"
        case ignoredPackages = "ignored_packages"
        case includeForks = "include_forks"
        case includeArchived = "include_archived"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        excludedOwners = container.value(.excludedOwners, or: [])
        extraRepositories = container.value(.extraRepositories, or: [])
        ignoredRepositories = container.value(.ignoredRepositories, or: [])
        ignoredPackages = container.value(.ignoredPackages, or: [])
        includeForks = container.value(.includeForks, or: false)
        includeArchived = container.value(.includeArchived, or: false)
    }
}

extension AppSettings.Refresh {
    enum CodingKeys: String, CodingKey {
        case intervalMinutes = "interval_minutes"
        case onWake = "on_wake"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // F8: at least one minute.
        intervalMinutes = min(max(container.value(.intervalMinutes, or: 5), 1), 24 * 60)
        onWake = container.value(.onWake, or: true)
    }
}

extension AppSettings.Notifications {
    enum CodingKeys: String, CodingKey {
        case securityUpdates = "security_updates"
        case ciFailed = "ci_failed"
        case agentPrepared = "agent_prepared"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        securityUpdates = container.value(.securityUpdates, or: true)
        ciFailed = container.value(.ciFailed, or: true)
        agentPrepared = container.value(.agentPrepared, or: true)
    }
}

extension AppSettings.Agent {
    enum CodingKeys: String, CodingKey {
        case label
        case branchPrefix = "branch_prefix"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        label = container.value(.label, or: "maintenance-agent")
        branchPrefix = container.value(.branchPrefix, or: "maintenance/")
    }
}

extension AppSettings.General {
    enum CodingKeys: String, CodingKey {
        case language, theme
        case launchAtLogin = "launch_at_login"
        case logLevel = "log_level"
        case diagnosticsIncludeNames = "diagnostics_include_names"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        language = container.value(.language, or: .system)
        theme = container.value(.theme, or: .system)
        launchAtLogin = container.value(.launchAtLogin, or: false)
        logLevel = container.value(.logLevel, or: .info)
        diagnosticsIncludeNames = container.value(.diagnosticsIncludeNames, or: false)
    }
}

/// The filter as it is written to the file: lists of names instead of sets, in a stable order.
private struct StoredFilter: Codable {
    var updateTypes: [String] = []
    var ciStatuses: [String] = []
    var origins: [String] = []
    var securityOnly = false
    var text = ""

    enum CodingKeys: String, CodingKey {
        case updateTypes = "update_types"
        case ciStatuses = "ci_statuses"
        case origins
        case securityOnly = "security_only"
        case text
    }

    init() {}

    init(_ filter: ListFilter) {
        updateTypes = filter.updateTypes.map(\.rawValue).sorted()
        ciStatuses = filter.ciStatuses.map(\.rawValue).sorted()
        origins = filter.origins.map(\.rawValue).sorted()
        securityOnly = filter.securityOnly
        text = filter.text
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        updateTypes = container.value(.updateTypes, or: [])
        ciStatuses = container.value(.ciStatuses, or: [])
        origins = container.value(.origins, or: [])
        securityOnly = container.value(.securityOnly, or: false)
        text = container.value(.text, or: "")
    }

    /// Names this version does not know are dropped.
    var filter: ListFilter {
        ListFilter(
            updateTypes: Set(updateTypes.compactMap(UpdateType.init(rawValue:))),
            ciStatuses: Set(ciStatuses.compactMap(CIStatus.init(rawValue:))),
            origins: Set(origins.compactMap(Origin.init(rawValue:))),
            securityOnly: securityOnly,
            text: text
        )
    }
}
