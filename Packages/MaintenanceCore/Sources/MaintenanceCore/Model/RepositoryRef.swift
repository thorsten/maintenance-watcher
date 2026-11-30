import Foundation

/// Identifies one repository on one host.
public struct RepositoryRef: Hashable, Codable, Sendable {
    public let host: String
    public let owner: String
    public let name: String
    public let webURL: URL

    public init(host: String, owner: String, name: String, webURL: URL) {
        self.host = host
        self.owner = owner
        self.name = name
        self.webURL = webURL
    }

    /// `owner/name`, as hosting platforms display it.
    public var fullName: String { "\(owner)/\(name)" }
}
