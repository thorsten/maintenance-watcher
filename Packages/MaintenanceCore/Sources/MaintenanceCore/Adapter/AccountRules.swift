import Foundation

/// A host name as the app accepts it: ASCII letters, digits, dots and hyphens, starting with a letter or a digit.
///
/// One rule for the settings form, for the argument of `gh` and for the address every adapter builds, so that
/// a host is never a command-line option, never carries a port, a path or a user, and means the same everywhere.
public enum HostName {
    public static func isValid(_ host: String) -> Bool {
        guard let first = host.first, first.isASCII, first.isLetter || first.isNumber else { return false }
        return host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
    }
}

/// What the app has to know about a platform to set up an account on it. Every adapter supplies the rules of its
/// platform; the app asks them and knows none of it itself.
public struct AccountRules: Sendable {
    public let platform: Platform
    /// The one host of the platform, when it has only one. The account's host is then never asked for.
    public let fixedHost: String?
    /// True when the account's login names an organisation of the platform instead of a user: it is required,
    /// and it is the first path segment of every link the account may open.
    public let loginIsOrganization: Bool
    /// True when the platform's command-line tool can supply the token.
    public let tokenFromCLI: Bool
    /// True when the platform reports linked security alerts, a request budget and what the token may do.
    public let reportsAlertsAndRights: Bool
    private let validLogin: @Sendable (String) -> Bool
    private let repository: @Sendable (_ entry: String, _ host: String, _ login: String) -> RepositoryRef?

    public init(
        platform: Platform,
        fixedHost: String? = nil,
        loginIsOrganization: Bool = false,
        tokenFromCLI: Bool = false,
        reportsAlertsAndRights: Bool = false,
        isValidLogin: @escaping @Sendable (String) -> Bool,
        extraRepository: @escaping @Sendable (_ entry: String, _ host: String, _ login: String) -> RepositoryRef?
    ) {
        self.platform = platform
        self.fixedHost = fixedHost
        self.loginIsOrganization = loginIsOrganization
        self.tokenFromCLI = tokenFromCLI
        self.reportsAlertsAndRights = reportsAlertsAndRights
        validLogin = isValidLogin
        repository = extraRepository
    }

    /// Whether `login` can be the login of an account on this platform. An empty login is never valid here; a
    /// platform whose login may be left out is asked only when one was entered.
    public func isValidLogin(_ login: String) -> Bool {
        validLogin(login)
    }

    /// The repository an entry of the settings names for an account on `host` with `login`, in the form the
    /// platform's own paths have; nil when the entry is no such path.
    public func extraRepository(_ entry: String, host: String, login: String) -> RepositoryRef? {
        repository(entry, host, login)
    }

    /// The first path segment of the links an account with `login` may open; nil when the host alone decides.
    public func linkPathPrefix(login: String) -> String? {
        loginIsOrganization ? login : nil
    }
}
