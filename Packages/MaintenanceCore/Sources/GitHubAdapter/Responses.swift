import Foundation
import MaintenanceCore

// The shapes of GitHub's GraphQL answers. Everything that can be absent is optional, so that one odd
// pull request never fails a whole refresh.

struct Envelope<Payload: Decodable & Sendable>: Decodable, Sendable {
    var data: Payload?
    var errors: [GraphQLError]?
}

struct GraphQLError: Decodable, Sendable {
    var type: String?
    var message: String?
}

struct RateLimitNode: Decodable, Sendable {
    var limit: Int
    var remaining: Int
    var resetAt: Date

    var status: RateLimitStatus { RateLimitStatus(limit: limit, remaining: remaining, resetAt: resetAt) }
}

/// Implemented by every payload, so the client can read the budget after each request.
protocol RateLimited {
    var rateLimit: RateLimitNode? { get }
}

struct Nodes<Node: Decodable & Sendable>: Decodable, Sendable {
    var nodes: [Node?]?
}

struct ViewerPayload: Decodable, RateLimited, Sendable {
    struct Viewer: Decodable, Sendable {
        var login: String
        var name: String?
        var organizations: Nodes<Owner>?
    }

    var viewer: Viewer
    var rateLimit: RateLimitNode?
}

struct Owner: Decodable, Sendable {
    var login: String
}

struct CandidatesPayload: Decodable, RateLimited, Sendable {
    struct Search: Decodable, Sendable {
        var pageInfo: PageInfo
        var nodes: [Lenient<CandidateNode>?]?
    }

    struct PageInfo: Decodable, Sendable {
        var hasNextPage: Bool
        var endCursor: String?
    }

    var search: Search
    var rateLimit: RateLimitNode?
}

/// What step one reads about a pull request.
struct CandidateNode: Decodable, Sendable {
    struct Repository: Decodable, Sendable {
        var name: String
        var isFork: Bool
        var isArchived: Bool
        var owner: Owner
    }

    var id: String
    var title: String
    var author: Owner?
    var headRefName: String
    /// True when the branch is in another repository, a fork. Anyone can open such a pull request.
    var isCrossRepository: Bool?
    var labels: Nodes<PullRequestNode.Label>?
    var repository: Repository
}

struct DetailsPayload: Decodable, RateLimited, Sendable {
    /// A pull request that was closed between the two steps comes back as null.
    var nodes: [Lenient<PullRequestNode>?]?
    var rateLimit: RateLimitNode?
}

/// Decodes to `nil` instead of throwing, so one malformed node is skipped and the rest of the page is kept.
struct Lenient<Value: Decodable & Sendable>: Decodable, Sendable {
    var value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

struct PullRequestNode: Decodable, Sendable {
    struct State: Decodable, Sendable {
        var state: String
    }

    struct CommitNode: Decodable, Sendable {
        struct Commit: Decodable, Sendable {
            var message: String
        }

        var commit: Commit
    }

    struct Label: Decodable, Sendable {
        var name: String
    }

    struct Repository: Decodable, Sendable {
        var name: String
        var url: URL
        var owner: Owner
    }

    var number: Int
    var title: String
    var url: URL
    var body: String?
    var isDraft: Bool
    var createdAt: Date
    var updatedAt: Date
    var author: Owner?
    var headRefName: String
    /// Whether the head branch is in a fork. Without the answer it counts as one.
    var isCrossRepository: Bool?
    var labels: Nodes<Label>?
    var reviewDecision: String?
    var viewerLatestReview: State?
    var mergeable: String?
    var statusCheckRollup: State?
    var commits: Nodes<CommitNode>?
    var repository: Repository
}

struct CommentsPayload: Decodable, RateLimited, Sendable {
    var nodes: [Lenient<CommentsNode>?]?
    var rateLimit: RateLimitNode?
}

/// The comments of one pull request.
struct CommentsNode: Decodable, Sendable {
    struct Repository: Decodable, Sendable {
        var name: String
        var owner: Owner
    }

    struct Comment: Decodable, Sendable {
        var author: Owner?
        var body: String?
        var updatedAt: Date
    }

    var number: Int
    var repository: Repository
    var comments: Nodes<Lenient<Comment>>?
}

/// The alerts answer has one key per repository alias (`r0`, `r1`, …) next to `rateLimit`.
struct AlertsPayload: Decodable, RateLimited, Sendable {
    struct Repository: Decodable, Sendable {
        struct Alert: Decodable, Sendable {
            struct Update: Decodable, Sendable {
                struct PullRequest: Decodable, Sendable {
                    var number: Int
                }

                var pullRequest: PullRequest?
            }

            var dependabotUpdate: Update?
        }

        var vulnerabilityAlerts: Nodes<Alert>?
    }

    var repositories: [Int: Repository] = [:]
    var rateLimit: RateLimitNode?

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }

        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        for key in container.allKeys {
            if key.stringValue == "rateLimit" {
                rateLimit = try? container.decode(RateLimitNode.self, forKey: key)
            } else if key.stringValue.hasPrefix("r"), let index = Int(key.stringValue.dropFirst()) {
                // A repository the token cannot read comes back as null.
                repositories[index] = try? container.decode(Repository.self, forKey: key)
            }
        }
    }
}
