/// Every GraphQL document the adapter sends. All of them are queries; there is no mutation and there must
/// never be one. Each field was checked against the live schema on 30 November and 1 December 2026
/// (`docs/GITHUB-QUERIES.md`).
enum Queries {
    /// The authenticated account and the organisations it is a member of.
    static let viewer = """
        query Viewer {
          viewer {
            login
            name
            organizations(first: 100) { nodes { login } }
          }
          rateLimit { cost limit remaining resetAt }
        }
        """

    /// Step one: one page of open pull requests for a search string, with only the fields that decide
    /// whether a pull request is a dependency update and which repository it is in. This search is quick;
    /// the full one is not (ADR 0013).
    static let candidates = """
        query Candidates($searchQuery: String!, $first: Int!, $after: String) {
          search(type: ISSUE, query: $searchQuery, first: $first, after: $after) {
            pageInfo { hasNextPage endCursor }
            nodes {
              ... on PullRequest {
                id
                title
                author { login }
                headRefName
                isCrossRepository
                labels(first: 30) { nodes { name } }
                repository { name isFork isArchived owner { login } }
              }
            }
          }
          rateLimit { cost limit remaining resetAt }
        }
        """

    /// Step two: everything the list shows, for the pull requests that step one kept.
    static let details = """
        query Details($ids: [ID!]!) {
          nodes(ids: $ids) {
            ... on PullRequest {
              number
              title
              url
              body
              isDraft
              createdAt
              updatedAt
              author { login }
              headRefName
              isCrossRepository
              labels(first: 30) { nodes { name } }
              reviewDecision
              viewerLatestReview { state }
              mergeable
              statusCheckRollup { state }
              commits(first: 5) { nodes { commit { message } } }
              repository { name url owner { login } }
            }
          }
          rateLimit { cost limit remaining resetAt }
        }
        """

    /// The comments of agent-prepared pull requests, where the agent leaves its status comment (agent
    /// convention, level 2). Only sent when step one found agent-prepared pull requests whose branch is in
    /// the repository itself. The newest comments are read, so a status comment posted late is still found.
    static let agentComments = """
        query AgentComments($ids: [ID!]!) {
          nodes(ids: $ids) {
            ... on PullRequest {
              number
              repository { name owner { login } }
              comments(last: 100) { nodes { author { login } body updatedAt } }
            }
          }
          rateLimit { cost limit remaining resetAt }
        }
        """

    /// Open Dependabot alerts of up to `count` repositories, with the pull request each alert links to.
    /// Repository names travel as variables, never as part of the document.
    static func securityAlerts(count: Int) -> String {
        let variables = (0..<count).map { "$owner\($0): String!, $name\($0): String!" }.joined(separator: ", ")
        let repositories = (0..<count).map { index in
            """
              r\(index): repository(owner: $owner\(index), name: $name\(index)) {
                vulnerabilityAlerts(states: OPEN, first: 100) { nodes { dependabotUpdate { pullRequest { number } } } }
              }
            """
        }
        return """
            query SecurityAlerts(\(variables)) {
            \(repositories.joined(separator: "\n"))
              rateLimit { cost limit remaining resetAt }
            }
            """
    }
}
