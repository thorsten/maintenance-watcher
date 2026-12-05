import Foundation
import MaintenanceCore

extension AppSettings {
    /// One account on one host. Its id never changes; it keys the token, the cache and the account's state.
    struct Account: Codable, Equatable, Identifiable {
        var id: AccountID
        /// Kept as written, so that an entry for a platform this version does not know survives a save.
        var platform = "github"
        var host = "github.com"
        /// The account name on the host. Empty means the host's active `gh` account.
        var login = ""
        var credentialSource = CredentialSource.automatic
        /// Where `gh` is, when it is not at a Homebrew location.
        var ghPath = ""
        var scope = FetchScope()

        static let `default` = Account(id: .primary)

        /// The platforms this version can use, in the order the pickers show them.
        static let platforms: [Platform] = [.gitHub, .gitLab, .azureDevOps]

        /// The name a platform is stored under in `settings.json`: `github`, `gitlab`. The pickers tag their
        /// entries with it.
        static func storedName(of platform: Platform) -> String {
            platform.rawValue.lowercased()
        }

        /// A host as the settings hold it: trimmed and in lower case. The host goes into every pull request's
        /// id, so two spellings of one host would list one pull request twice.
        static func normalizedHost(_ host: String) -> String {
            host.trimmingCharacters(in: .whitespaces).lowercased()
        }

        /// A platform as the settings hold it: a platform this version knows under its stored name, so the pickers
        /// find it whatever case the file used; any other platform as written.
        static func normalizedPlatform(_ platform: String) -> String {
            platforms.first { storedName(of: $0) == platform.lowercased() }.map(storedName(of:)) ?? platform
        }

        /// The account with its platform and host as the settings hold them. An account of a platform with one
        /// host has that host, and an organisation is trimmed.
        var normalized: Self {
            var account = self
            account.platform = Self.normalizedPlatform(platform)
            account.host = Self.normalizedHost(host)
            if let fixed = account.rules?.fixedHost { account.host = fixed }
            if account.rules?.loginIsOrganization == true {
                account.login = account.login.trimmingCharacters(in: .whitespaces)
            }
            return account
        }
    }

    /// What is fetched for one account.
    struct FetchScope: Codable, Equatable {
        /// Owners that are switched off.
        var excludedOwners: [String] = []
        /// Single repositories as `owner/name`.
        var extraRepositories: [String] = []
        var includeForks = false
        var includeArchived = false
    }

    /// Accounts this version can use: known platform, in order.
    var usableAccounts: [Account] {
        accounts.filter { $0.knownPlatform != nil }
    }

    /// False when another account already has this identity.
    func canAdd(_ account: Account) -> Bool {
        !accounts.contains { $0.identity == account.identity }
    }
}

extension AppSettings.Account {
    /// The platform when this version knows it; nil keeps the entry in the file but unused.
    var knownPlatform: Platform? {
        Self.platforms.first { Self.storedName(of: $0) == platform.lowercased() }
    }

    /// What the platform's adapter says about accounts on it; nil for a platform this version does not know.
    var rules: AccountRules? { knownPlatform.map(AdapterFactory.rules(for:)) }

    /// The organisation of the account, on a platform whose login names one: the login. Nil otherwise.
    var organization: String? { rules?.loginIsOrganization == true ? login : nil }

    /// The first path segment of the links this account may open, when its platform has one (the organisation).
    /// Nil for a platform whose links are checked by host only.
    var linkPathPrefix: String? { rules?.linkPathPrefix(login: login) }

    /// True when `gh` may supply the token. An account of a platform without it never starts a process.
    var usesCLI: Bool { rules?.tokenFromCLI ?? false }

    /// True when the platform reports linked security alerts, the request budget and the rights of the token.
    /// Without them Diagnostics explains how the platform is handled instead of calling them unavailable.
    var reportsAlertsAndRights: Bool { rules?.reportsAlertsAndRights ?? false }

    /// `host`, with the login in brackets when it is set: "github.com (work)".
    var displayName: String {
        login.isEmpty ? host : "\(host) (\(login))"
    }

    /// What makes two accounts the same: platform, host and login, without case.
    var identity: String {
        [platform, host, login].map { $0.lowercased() }.joined(separator: "\n")
    }

    /// The account without what it fetches: what decides where and how the app connects.
    var connection: Self {
        var account = self
        account.scope = AppSettings.FetchScope()
        return account
    }

    /// The scope a refresh of this account uses. Entries that are not a repository path of the platform are left
    /// out; the platform's adapter says what such a path is. An account of a platform this version does not know
    /// is never refreshed; its entries are read like GitHub's, as before.
    var adapterScope: Scope {
        let rules = rules ?? AdapterFactory.rules(for: .gitHub)
        return Scope(
            excludedOwners: scope.excludedOwners,
            extraRepositories: scope.extraRepositories.compactMap {
                rules.extraRepository($0, host: host, login: login)
            },
            includeForks: scope.includeForks,
            includeArchived: scope.includeArchived
        )
    }
}

// MARK: Coding

extension AppSettings.Account {
    enum CodingKeys: String, CodingKey {
        case id, platform, host, login, scope
        case credentialSource = "credential_source"
        case ghPath = "gh_path"
    }

    /// Throws when the entry has no id; the list leaves such an entry out.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = (try? container.decodeIfPresent(AccountID.self, forKey: .id)) ?? nil,
            !id.rawValue.trimmingCharacters(in: .whitespaces).isEmpty
        else {
            throw DecodingError.keyNotFound(
                CodingKeys.id, .init(codingPath: container.codingPath, debugDescription: "An account needs an id.")
            )
        }
        self.init(id: id, connection: container)
        platform = Self.normalizedPlatform(container.value(.platform, or: platform))
        login = container.value(.login, or: login).trimmingCharacters(in: .whitespaces)
        if let fixed = rules?.fixedHost { host = fixed }
        scope = container.value(.scope, or: scope)
    }

    /// An account with the host, credential source and `gh` path that `container` holds, defaults otherwise.
    private init(id: AccountID, connection container: KeyedDecodingContainer<CodingKeys>?) {
        self.init(id: id)
        guard let container else { return }
        let host = Self.normalizedHost(container.value(.host, or: self.host))
        if !host.isEmpty { self.host = host }
        credentialSource = container.value(.credentialSource, or: credentialSource)
        ghPath = container.value(.ghPath, or: ghPath)
    }

    /// The accounts of a settings file. With an `accounts` key, its entries without an id, and those whose id
    /// or identity an earlier entry already has, are left out. Without one, the version 1 `account` and the
    /// fetch part of the old `scope` become the account `primary`. Never empty.
    static func list(from container: KeyedDecodingContainer<AppSettings.CodingKeys>) -> [Self] {
        let accounts: [Self]
        if container.contains(.accounts) {
            accounts = unique(container.value(.accounts, or: [Entry]()).compactMap(\.account))
        } else {
            var account = Self(
                id: .primary, connection: try? container.nestedContainer(keyedBy: CodingKeys.self, forKey: .account)
            )
            account.scope = container.value(.scope, or: account.scope)
            accounts = [account]
        }
        return accounts.isEmpty ? [.default] : accounts
    }

    private static func unique(_ accounts: [Self]) -> [Self] {
        var ids: Set<AccountID> = []
        var identities: Set<String> = []
        return accounts.filter { account in
            guard !ids.contains(account.id), !identities.contains(account.identity) else { return false }
            ids.insert(account.id)
            identities.insert(account.identity)
            return true
        }
    }

    /// One entry of the list; nil when it cannot be read as an account.
    private struct Entry: Decodable {
        let account: AppSettings.Account?

        init(from decoder: any Decoder) throws {
            account = try? AppSettings.Account(from: decoder)
        }
    }
}

extension AppSettings.FetchScope {
    enum CodingKeys: String, CodingKey {
        case excludedOwners = "excluded_owners"
        case extraRepositories = "extra_repositories"
        case includeForks = "include_forks"
        case includeArchived = "include_archived"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        excludedOwners = container.value(.excludedOwners, or: [])
        extraRepositories = container.value(.extraRepositories, or: [])
        includeForks = container.value(.includeForks, or: false)
        includeArchived = container.value(.includeArchived, or: false)
    }
}
