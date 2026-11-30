/// A hosting platform that an adapter can talk to.
public enum Platform: String, CaseIterable, Codable, Sendable {
    case gitHub
    case gitLab
    case azureDevOps
}
