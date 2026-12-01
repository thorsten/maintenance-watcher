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

        /// A host as the settings hold it: trimmed and in lower case. The host goes into every pull request's
        /// id, so two spellings of one host would list one pull request twice.
        static func normalizedHost(_ host: String) -> String {
            host.trimmingCharacters(in: .whitespaces).lowercased()
        }

        /// The account with its host as the settings hold it.
        var normalized: Self {
            var account = self
            account.host = Self.normalizedHost(host)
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
        switch platform.lowercased() {
        case "github": .gitHub
        default: nil
        }
    }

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

    /// The scope a refresh of this account uses. Entries that are not `owner/name` are left out.
    var adapterScope: Scope {
        let host = self.host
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
        platform = container.value(.platform, or: platform)
        login = container.value(.login, or: login).trimmingCharacters(in: .whitespaces)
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
