import Foundation
import MaintenanceCore

extension AzureDevOpsAdapter {
    /// What the app has to know to set up an Azure DevOps account: one host, and the organisation as the login.
    public static let accountRules = AccountRules(
        platform: .azureDevOps,
        fixedHost: RESTClient.host,
        loginIsOrganization: true,
        isValidLogin: RESTClient.isValidOrganization,
        extraRepository: extraRepository
    )

    /// `project/repository`, split at the first slash: a repository name may hold one, a project name not. Both
    /// parts must be non-empty, not `.` or `..`, and free of control characters. The address is the repository's
    /// page, `/<organisation>/<project>/_git/<repository>`, with every part percent-encoded.
    private static func extraRepository(_ entry: String, host: String, login organization: String) -> RepositoryRef? {
        let parts = entry.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard RESTClient.isValidOrganization(organization), parts.count == 2,
            parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
            !entry.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.percentEncodedPath = [organization, parts[0], "_git", parts[1]]
            .map { "/" + encodedSegment($0) }.joined()
        guard let url = components.url else { return nil }
        return RepositoryRef(host: host, owner: "\(organization)/\(parts[0])", name: parts[1], webURL: url)
    }

    private static func encodedSegment(_ segment: String) -> String {
        segment.addingPercentEncoding(
            withAllowedCharacters: CharacterSet(
                charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? segment
    }
}
