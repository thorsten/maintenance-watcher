import Foundation
import MaintenanceCore
import Security

/// What a token belongs to. A token is handed out only for the platform and host it was saved for.
struct TokenKey: Hashable, Sendable {
    var account: AccountID
    /// Compared without case: an account stored by hand as `GitHub` is the same as `github`.
    var platform: String
    /// Compared without case.
    var host: String

    init(_ account: AppSettings.Account) {
        self.account = account.id
        platform = account.platform
        host = account.host
    }

    static func == (lhs: TokenKey, rhs: TokenKey) -> Bool {
        lhs.account == rhs.account && lhs.platform.lowercased() == rhs.platform.lowercased()
            && lhs.host.lowercased() == rhs.host.lowercased()
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(account)
        hasher.combine(platform.lowercased())
        hasher.combine(host.lowercased())
    }
}

/// Keeps the owner's own tokens, one per account. The only implementation that persists is the system
/// keychain; a token never goes into `settings.json`, a log or an error.
protocol TokenStoring: Sendable {
    func token(for key: TokenKey) -> String?
    func hasToken(for key: TokenKey) -> Bool
    @discardableResult func save(_ token: String, for key: TokenKey) -> Bool
    /// Removes every token of the account, whatever host it was saved for.
    @discardableResult func delete(account: AccountID) -> Bool
}

/// How tokens are named in the keychain: `<id>|<platform>|<host lowercased>`, each part with `%` and `|`
/// escaped, so that no account can name another account's entry. The single-account versions named the
/// entry after the host only; such an entry contains no `|` and belongs to the account `primary`.
enum TokenLayout {
    private static let separator = "|"

    /// The name of the key's entry.
    static func attribute(for key: TokenKey) -> String {
        [key.account.rawValue, key.platform, key.host.lowercased()].map(escaped).joined(separator: separator)
    }

    /// True when `attribute` is the key's entry with its platform written in another case. Settings written by
    /// hand could hold `GitHub`; the settings now keep the platform in lower case, and the token saved under the
    /// old spelling is still the account's. Account and host must match as they are in `attribute(for:)`.
    static func isOtherSpelling(_ attribute: String, of key: TokenKey) -> Bool {
        let own = self.attribute(for: key)
        guard attribute != own else { return false }
        let theirs = attribute.components(separatedBy: separator)
        let ours = own.components(separatedBy: separator)
        return theirs.count == 3 && ours.count == 3 && theirs[0] == ours[0] && theirs[2] == ours[2]
            && theirs[1].lowercased() == ours[1].lowercased()
    }

    /// The name of the old entry the key may fall back to: only for the account `primary` on GitHub (the
    /// single-account versions knew no other platform), only for the host the entry is named after. Nil when
    /// there is no such fallback.
    static func legacyAttribute(for key: TokenKey) -> String? {
        let host = key.host.lowercased()
        guard key.account == .primary, key.platform.lowercased() == "github", !host.isEmpty,
            !host.contains(separator)
        else { return nil }
        return host
    }

    /// True when the entry is one of the account's, whatever platform and host it was saved for.
    static func belongs(_ attribute: String, to account: AccountID) -> Bool {
        attribute.hasPrefix(escaped(account.rawValue) + separator)
    }

    /// True for an entry in the layout of the single-account versions.
    static func isLegacy(_ attribute: String) -> Bool {
        !attribute.contains(separator)
    }

    /// True when removing the account's tokens removes this entry: the account's own, and for `primary` also
    /// every old entry, so that no later account can inherit one.
    static func isRemoved(_ attribute: String, deleting account: AccountID) -> Bool {
        belongs(attribute, to: account) || (account == .primary && isLegacy(attribute))
    }

    private static func escaped(_ part: String) -> String {
        part.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: separator, with: "%7C")
    }
}

/// One generic password per account in the login keychain, named by `TokenLayout`.
struct KeychainTokenStore: TokenStoring {
    var service = "info.rinne.maintenance-watcher.token"

    private func query(_ attribute: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: attribute,
        ]
    }

    private func read(_ attribute: String) -> String? {
        var query = query(attribute)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
            let token = String(data: data, encoding: .utf8), !token.isEmpty
        else { return nil }
        return token
    }

    private func exists(_ attribute: String) -> Bool {
        var query = query(attribute)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    /// The names of every entry of the service. Only names are read, never a token.
    private func attributes() -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var items: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &items) == errSecSuccess,
            let list = items as? [[String: Any]]
        else { return [] }
        return list.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    /// Removes the matching entries; true when none is left.
    private func remove(where matches: (String) -> Bool) -> Bool {
        attributes().filter(matches).allSatisfy { attribute in
            let status = SecItemDelete(query(attribute) as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
    }

    func token(for key: TokenKey) -> String? {
        if let token = read(TokenLayout.attribute(for: key)) { return token }
        if let spelling = attributes().first(where: { TokenLayout.isOtherSpelling($0, of: key) }),
            let token = read(spelling)
        {
            // Taken over under the current spelling; the other entries of the account are retired.
            add(token, for: key, retiring: { TokenLayout.belongs($0, to: key.account) })
            return token
        }
        guard let legacy = TokenLayout.legacyAttribute(for: key), let token = read(legacy) else { return nil }
        // Taken over into the current layout; the old entry stays until a token is saved or removed.
        add(token, for: key, retiring: { TokenLayout.belongs($0, to: key.account) })
        return token
    }

    func hasToken(for key: TokenKey) -> Bool {
        exists(TokenLayout.attribute(for: key)) || attributes().contains { TokenLayout.isOtherSpelling($0, of: key) }
            || TokenLayout.legacyAttribute(for: key).map(exists) == true
    }

    @discardableResult
    /// Replaces every token of the account; for `primary` also the old entry, so that a token the owner
    /// replaced never comes back through the fallback.
    func save(_ token: String, for key: TokenKey) -> Bool {
        add(token, for: key, retiring: { TokenLayout.isRemoved($0, deleting: key.account) })
    }

    /// Stores the token under the key's entry, then removes the other entries `retiring` names. They stay when
    /// the token could not be stored, so a token that is taken over from another entry is never lost; a token
    /// already stored under the key stays as it was then.
    @discardableResult
    private func add(_ token: String, for key: TokenKey, retiring: (String) -> Bool) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return false }
        let target = TokenLayout.attribute(for: key)
        let label = "Maintenance Watcher token (\(key.host.lowercased()))"
        // An entry of the same name is changed in place. Deleting it first would lose the token when the
        // keychain then refuses the new one.
        let changes: [String: Any] = [kSecValueData as String: data, kSecAttrLabel as String: label]
        var status = SecItemUpdate(query(target) as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            let attributes = query(target).merging(changes) { _, new in new }
            status = SecItemAdd(attributes as CFDictionary, nil)
        }
        guard status == errSecSuccess else { return false }
        _ = remove { $0 != target && retiring($0) }
        return true
    }

    @discardableResult
    func delete(account: AccountID) -> Bool {
        remove { TokenLayout.isRemoved($0, deleting: account) }
    }
}

/// Finds the token for one account: the GitHub CLI first, then the own token; or only the own token.
struct CredentialResolver: Sendable {
    enum Origin: Equatable {
        case githubCLI
        case ownToken
    }

    var account: AppSettings.Account
    var cli: GitHubCLI
    var store: any TokenStoring

    /// The token and where it came from. Throws `AdapterError.auth` when no source has one.
    func resolve() async throws -> (token: String, origin: Origin) {
        if account.usesCLI, account.credentialSource == .automatic,
            let token = try? await cli.token(host: account.host, login: account.login)
        {
            return (token, .githubCLI)
        }
        if let token = store.token(for: TokenKey(account)) {
            return (token, .ownToken)
        }
        throw AdapterError.auth
    }

    func token() async throws -> String {
        try await resolve().token
    }
}

/// Keeps a looked-up token for the length of a refresh, in memory only, so that the requests of one refresh
/// do not each start `gh` (ADR 0027). The adapter still asks for the token with every request and stores none.
///
/// Requests at the same time share one lookup. A failed lookup is not kept, and neither is a token the lookup
/// says must not be kept: one from the keychain is cheap to read and may have just been replaced in Settings.
actor TokenMemo {
    typealias Lookup = @Sendable () async throws -> (token: String, mayKeep: Bool)

    /// Longer than a usual refresh takes, short enough that the next scheduled one looks the token up again.
    static let defaultLifetime: TimeInterval = 10

    private let lifetime: TimeInterval
    private let now: @Sendable () -> Date
    private let lookup: Lookup
    private var kept: (token: String, until: Date)?
    private var running: Task<(token: String, mayKeep: Bool), any Error>?

    init(
        lifetime: TimeInterval = TokenMemo.defaultLifetime, now: @escaping @Sendable () -> Date = Date.init,
        lookup: @escaping Lookup
    ) {
        self.lifetime = lifetime
        self.now = now
        self.lookup = lookup
    }

    func token() async throws -> String {
        if let kept, kept.until > now() { return kept.token }
        kept = nil
        if let running { return try await running.value.token }
        let task = Task { [lookup] in try await lookup() }
        running = task
        defer { running = nil }
        let found = try await task.value
        if found.mayKeep {
            kept = (found.token, now().addingTimeInterval(lifetime))
        }
        return found.token
    }
}
