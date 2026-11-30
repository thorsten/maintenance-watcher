/// Every GraphQL document the adapter sends. All of them are queries; there is no mutation and there must
/// never be one. Each field was checked against the live schema on 30 November 2026 (`docs/GITHUB-QUERIES.md`).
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

    /// One page of open pull requests for a search string. Classification happens on the client.
    static let updatePullRequests = """
        query UpdatePullRequests($searchQuery: String!, $first: Int!, $after: String) {
          search(type: ISSUE, query: $searchQuery, first: $first, after: $after) {
            pageInfo { hasNextPage endCursor }
            nodes {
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
                labels(first: 30) { nodes { name } }
                reviewDecision
                viewerLatestReview { state }
                mergeable
                statusCheckRollup { state }
                commits(first: 5) { nodes { commit { message } } }
                repository { name nameWithOwner url isFork isArchived owner { login } }
              }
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
