/// Reads the scopes GitHub reports for a classic token (`X-OAuth-Scopes`).
///
/// The app works with any token that can read. When a token can also write, Settings shows a hint that
/// a read-only token is sufficient.
public enum TokenScopes {
    /// Scopes that only read.
    static let readOnly: Set<String> = [
        "read:org", "read:user", "user:email", "read:project", "read:packages", "read:discussion",
        "read:public_key", "read:gpg_key", "read:ssh_signing_key", "read:repo_hook", "read:enterprise",
        "read:audit_log", "repo:status", "security_events", "notifications",
    ]

    /// True when at least one scope allows a write. `nil` scopes (a fine-grained token reports none) are
    /// unknown, not read-only.
    public static func canWrite(_ scopes: [String]?) -> Bool? {
        guard let scopes else { return nil }
        return scopes.contains { !readOnly.contains($0.lowercased()) }
    }
}
