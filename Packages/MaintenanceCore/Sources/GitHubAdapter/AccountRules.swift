import Foundation
import MaintenanceCore

extension GitHubAdapter {
    /// What the app has to know to set up a GitHub account.
    public static let accountRules = AccountRules(
        platform: .gitHub,
        tokenFromCLI: true,
        reportsAlertsAndRights: true,
        isValidLogin: isValidLogin,
        extraRepository: extraRepository
    )

    /// A login starts with a letter or a digit and holds only letters, digits, `-` and `_` (managed accounts are
    /// named `handle_shortcode`), at most 100 characters.
    private static func isValidLogin(_ login: String) -> Bool {
        guard let first = login.first, login.count <= 100, first.isASCII, first.isLetter || first.isNumber else {
            return false
        }
        return login.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// `owner/name`: two parts, neither empty. The names are checked again where they become part of a search.
    private static func extraRepository(_ entry: String, host: String, login: String) -> RepositoryRef? {
        let parts = entry.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty,
            let url = URL(string: "https://\(host)/\(parts[0])/\(parts[1])")
        else { return nil }
        return RepositoryRef(host: host, owner: parts[0], name: parts[1], webURL: url)
    }
}
