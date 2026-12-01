import Foundation
import MaintenanceCore

// The shapes of GitLab's GraphQL answers. Everything that can be absent is optional, so that one odd merge
// request never fails a whole refresh. Links stay strings; `Mapping` decides whether they are acceptable.

/// Decodes to `nil` instead of throwing, so one malformed node is skipped and the rest of the page is kept.
struct Lenient<Value: Decodable & Sendable>: Decodable, Sendable {
    var value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

struct Nodes<Node: Decodable & Sendable>: Decodable, Sendable {
    var nodes: [Node?]?
}

struct PageInfo: Decodable, Sendable {
    var hasNextPage: Bool
    var endCursor: String?
}

/// One page of a connection.
struct Page<Node: Decodable & Sendable>: Decodable, Sendable {
    var pageInfo: PageInfo
    var nodes: [Lenient<Node>?]?
}

struct UserNode: Decodable, Sendable {
    var username: String
}

struct CurrentUserPayload: Decodable, Sendable {
    struct CurrentUser: Decodable, Sendable {
        var username: String
        var name: String?
    }

    /// `null` without a valid token.
    var currentUser: CurrentUser?
}

struct ProjectsPayload: Decodable, Sendable {
    var projects: Page<ProjectNode>?
}

struct ProjectNode: Decodable, Sendable {
    var fullPath: String
    var webUrl: String?
    var archived: Bool?
    var isFork: Bool

    enum CodingKeys: String, CodingKey {
        case fullPath, webUrl, archived
        case isFork = "isForked"
    }
}

/// The answer of `Queries.mergeRequests(count:)`: one key per project alias (`p0`, `p1`, …).
struct MergeRequestsPayload: Decodable, Sendable {
    /// By the index of the alias. A project the token cannot read comes back as null and is missing here.
    var projects: [Int: ProjectMergeRequests] = [:]

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }

        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        for key in container.allKeys where key.stringValue.hasPrefix("p") {
            if let index = Int(key.stringValue.dropFirst()) {
                projects[index] = try? container.decode(ProjectMergeRequests.self, forKey: key)
            }
        }
    }
}

/// A project and one page of its open merge requests.
struct ProjectMergeRequests: Decodable, Sendable {
    var project: ProjectNode
    var mergeRequests: Page<MergeRequestNode>?

    private enum CodingKeys: String, CodingKey {
        case mergeRequests
    }

    init(from decoder: any Decoder) throws {
        project = try ProjectNode(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mergeRequests = try? container.decodeIfPresent(Page<MergeRequestNode>.self, forKey: .mergeRequests)
    }
}

struct MergeRequestNode: Decodable, Sendable {
    struct Label: Decodable, Sendable {
        var title: String
    }

    struct Pipeline: Decodable, Sendable {
        var status: String?
    }

    struct Reviewer: Decodable, Sendable {
        struct Interaction: Decodable, Sendable {
            var reviewState: String?
        }

        var username: String
        var mergeRequestInteraction: Interaction?
    }

    /// A number in a string. `Mapping` drops the merge request when it is not a positive integer.
    var iid: String
    var title: String
    var description: String?
    var webUrl: String?
    var createdAt: Date
    var updatedAt: Date
    var draft: Bool
    var sourceBranch: String
    var sourceProjectId: Int?
    var targetProjectId: Int?
    /// `null` for a deleted account.
    var author: UserNode?
    var labels: Nodes<Label>?
    var headPipeline: Pipeline?
    var approved: Bool?
    var approvedBy: Nodes<UserNode>?
    var conflicts: Bool?
    var detailedMergeStatus: String?
    var reviewers: Nodes<Reviewer>?
}

struct NotesPayload: Decodable, Sendable {
    struct Project: Decodable, Sendable {
        var mergeRequests: Nodes<Lenient<MergeRequestNotes>>?
    }

    /// `null` when the project cannot be read.
    var project: Project?
}

/// The notes of one merge request.
struct MergeRequestNotes: Decodable, Sendable {
    var iid: String
    var notes: Nodes<Lenient<NoteNode>>?
}

struct NoteNode: Decodable, Sendable {
    /// `null` for a deleted account.
    var author: UserNode?
    var body: String?
    var updatedAt: Date
    /// True for the notes GitLab writes itself, such as "assigned to" or "changed the description".
    var system: Bool
}
