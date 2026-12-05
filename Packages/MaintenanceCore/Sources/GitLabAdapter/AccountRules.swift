import Foundation
import MaintenanceCore

extension GitLabAdapter {
    /// What the app has to know to set up a GitLab account.
    public static let accountRules = AccountRules(
        platform: .gitLab,
        isValidLogin: isValidLogin,
        extraRepository: extraRepository
    )

    /// The login of a GitLab account is only a label that tells accounts on one host apart. It starts with a
    /// letter or a digit and holds letters, digits, `-`, `_` and `.`, at most 100 characters.
    private static func isValidLogin(_ login: String) -> Bool {
        guard let first = login.first, login.count <= 100, first.isASCII, first.isLetter || first.isNumber else {
            return false
        }
        return login.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }
    }

    /// A full project path of two or more parts (`Mapping.isValidPath`): the namespace is the owner, the last
    /// part the name.
    private static func extraRepository(_ entry: String, host: String, login: String) -> RepositoryRef? {
        guard Mapping.isValidPath(entry), let path = Mapping.split(fullPath: entry),
            let url = URL(string: "https://\(host)/\(path.owner)/\(path.name)")
        else { return nil }
        return RepositoryRef(host: host, owner: path.owner, name: path.name, webURL: url)
    }
}
