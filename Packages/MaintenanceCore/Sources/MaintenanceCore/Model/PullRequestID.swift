/// Stable identity of a pull request across refreshes: platform, host, repository and number.
public struct PullRequestID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let platform: Platform
    public let host: String
    public let owner: String
    public let repository: String
    public let number: Int

    public init(platform: Platform, host: String, owner: String, repository: String, number: Int) {
        self.platform = platform
        self.host = host
        self.owner = owner
        self.repository = repository
        self.number = number
    }

    public init(platform: Platform, repository: RepositoryRef, number: Int) {
        self.init(
            platform: platform,
            host: repository.host,
            owner: repository.owner,
            repository: repository.name,
            number: number
        )
    }

    public var description: String { "\(platform.rawValue):\(host)/\(owner)/\(repository)#\(number)" }
}
