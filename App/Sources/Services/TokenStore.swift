import Foundation
import MaintenanceCore
import Security

/// Keeps the owner's own token. The only implementation that persists is the system keychain; the token
/// never goes into `settings.json`, a log or an error.
protocol TokenStoring: Sendable {
    func token(host: String) -> String?
    func hasToken(host: String) -> Bool
    @discardableResult func save(_ token: String, host: String) -> Bool
    @discardableResult func delete(host: String) -> Bool
}

extension TokenStoring {
    func hasToken(host: String) -> Bool { token(host: host) != nil }
}

/// One generic password per host in the login keychain.
struct KeychainTokenStore: TokenStoring {
    var service = "info.rinne.maintenance-watcher.token"

    private func query(host: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: host.lowercased(),
        ]
    }

    func token(host: String) -> String? {
        var query = query(host: host)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
            let token = String(data: data, encoding: .utf8), !token.isEmpty
        else { return nil }
        return token
    }

    func hasToken(host: String) -> Bool {
        var query = query(host: host)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    func save(_ token: String, host: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return false }
        SecItemDelete(query(host: host) as CFDictionary)
        var attributes = query(host: host)
        attributes[kSecValueData as String] = data
        attributes[kSecAttrLabel as String] = "Maintenance Watcher token (\(host))"
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    func delete(host: String) -> Bool {
        let status = SecItemDelete(query(host: host) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

/// Finds the token for a request: the GitHub CLI first, then the own token; or only the own token.
struct CredentialResolver: Sendable {
    enum Origin: Equatable {
        case githubCLI
        case ownToken
    }

    var source: AppSettings.CredentialSource
    var cli: GitHubCLI
    var store: any TokenStoring

    /// The token and where it came from. Throws `AdapterError.auth` when no source has one.
    func resolve(host: String) async throws -> (token: String, origin: Origin) {
        if source == .automatic, let token = try? await cli.token(host: host) {
            return (token, .githubCLI)
        }
        if let token = store.token(host: host) {
            return (token, .ownToken)
        }
        throw AdapterError.auth
    }

    func token(host: String) async throws -> String {
        try await resolve(host: host).token
    }
}
