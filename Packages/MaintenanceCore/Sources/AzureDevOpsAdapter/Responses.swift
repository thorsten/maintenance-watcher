import Foundation

// The shapes of Azure DevOps' answers. Everything that can be absent is optional, so that one odd entry never
// fails a whole refresh. Links stay strings; `Mapping` decides whether they are acceptable.

/// Azure DevOps' dates: ISO 8601, with fractional seconds (up to seven digits) or without.
enum AzureDate {
    static func decode(_ decoder: any Decoder) throws -> Date {
        let text = try decoder.singleValueContainer().decode(String.self)
        if let date = parse(text) { return date }
        throw DecodingError.dataCorrupted(
            .init(codingPath: decoder.codingPath, debugDescription: "Not an ISO 8601 date."))
    }

    static func parse(_ text: String) -> Date? {
        // Formatters are not Sendable; one per call keeps this free of shared state.
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }
}

/// Decodes to `nil` instead of throwing, so one malformed entry is skipped and the rest of the list is kept.
struct LossyItem<Item: Decodable & Sendable>: Decodable, Sendable {
    var value: Item?

    init(from decoder: any Decoder) throws {
        value = try? Item(from: decoder)
    }
}

/// A list answer: the entries are under `value`.
struct ListEnvelope<Item: Decodable & Sendable>: Decodable, Sendable {
    var value: [LossyItem<Item>]
}

/// The answer of `Endpoints.identity()`. UNCONFIRMED: the names of the fields (assumption 1).
struct ConnectionData: Decodable, Sendable {
    struct AuthenticatedUser: Decodable, Sendable {
        var id: String
        var providerDisplayName: String?
    }

    var authenticatedUser: AuthenticatedUser
}

/// A person inside a pull request or a comment.
struct Identity: Decodable, Sendable {
    /// Optional: a missing id must not drop the pull request or the thread. Nothing matches a missing id.
    var id: String?
    var displayName: String?
}

struct Project: Decodable, Hashable, Sendable {
    var id: String
    var name: String
}

struct Repository: Decodable, Sendable {
    var id: String
    var name: String
    var webUrl: String?
    var isFork: Bool?
    var isDisabled: Bool?
    var project: Project?
}

struct Reviewer: Decodable, Sendable {
    var id: String?
    /// 10 approved, 5 approved with suggestions, 0 no vote, -5 waiting for the author, -10 rejected.
    var vote: Int?
}

struct Label: Decodable, Sendable {
    var name: String
}

struct ForkRepository: Decodable, Sendable {
    var id: String?
}

struct ForkSource: Decodable, Sendable {
    var repository: ForkRepository?
}

struct PullRequest: Decodable, Sendable {
    var pullRequestId: Int
    var title: String
    var description: String?
    var sourceRefName: String?
    var isDraft: Bool?
    var mergeStatus: String?
    var creationDate: Date
    var createdBy: Identity?
    var reviewers: [Reviewer]?
    /// UNCONFIRMED for the list (assumption 2): absent means no labels.
    var labels: [Label]?
    var forkSource: ForkSource?
    var repository: Repository?
}

struct PolicyEvaluation: Decodable, Sendable {
    var status: String?
    /// `configuration.type.id`.
    var typeID: String?

    private enum CodingKeys: String, CodingKey {
        case status, configuration
    }

    private struct Configuration: Decodable {
        struct PolicyType: Decodable {
            var id: String?
        }

        var type: PolicyType?
    }

    init(status: String?, typeID: String?) {
        self.status = status
        self.typeID = typeID
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        typeID = try container.decodeIfPresent(Configuration.self, forKey: .configuration)?.type?.id
    }
}

struct CommentThread: Sendable {
    var isDeleted: Bool?
    var comments: [ThreadComment]?
}

extension CommentThread: Decodable {
    private enum CodingKeys: String, CodingKey {
        case isDeleted, comments
    }

    /// The comments are decoded one by one: a malformed one is skipped and its neighbours are kept.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isDeleted = try container.decodeIfPresent(Bool.self, forKey: .isDeleted)
        comments = try container.decodeIfPresent([LossyItem<ThreadComment>].self, forKey: .comments)?
            .compactMap(\.value)
    }
}

struct ThreadComment: Decodable, Sendable {
    var author: Identity?
    var content: String?
    var commentType: String?
    var isDeleted: Bool?
    var lastUpdatedDate: Date?
}

/// The ids of the policy types, compared without case. Source: the sample of the policy configurations in
/// `docs/AZURE-DEVOPS-REQUESTS.md`, section "Policy types".
enum PolicyTypes {
    static let build: Set<String> = ["0609b952-1397-4640-95ec-e00a01b2c241"]
    /// UNCONFIRMED (assumption 3): the id of the status check policy is on no page read, so it stays empty and
    /// a status check does not count for the CI state.
    static let status: Set<String> = []
    /// "Minimum approval count" and "Required reviewers".
    static let reviewers: Set<String> = [
        "fa4e907d-c16b-4a4c-9dfa-4906e5d171dd", "fd2167ab-b0be-447a-8ec8-39368250530e",
    ]
}
