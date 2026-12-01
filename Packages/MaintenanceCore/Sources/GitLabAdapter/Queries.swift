/// Every GraphQL document the GitLab adapter sends. All of them are queries; there is no mutation and there
/// must never be one. Each field and argument is defined in GitLab's source at tag `v18.0.0-ee` outside `ee/`,
/// so it exists in 18.0 Community Edition (`docs/GITLAB-QUERIES.md`). Paths and iids travel as variables.
enum Queries {
    /// Merge requests per page and project. With `projectsPerDocument` projects, a document scores 145
    /// against GitLab's complexity limit of 200 for an anonymous and 250 for an authenticated request.
    static let mergeRequestsPerPage = 50

    /// Projects whose merge requests share one document.
    static let projectsPerDocument = 2

    /// Merge requests whose notes share one document. With 50, the document scores 67.
    static let notesBatchSize = 50

    /// The account the token belongs to.
    static let currentUser = """
        query CurrentUser {
          currentUser { username name }
        }
        """

    /// One page of the projects the account is a member of, directly or through a group.
    static let projects = """
        query Projects($first: Int!, $after: String) {
          projects(membership: true, first: $first, after: $after) {
            pageInfo { hasNextPage endCursor }
            nodes { fullPath webUrl archived isForked }
          }
        }
        """

    /// The open merge requests of `count` projects in one document, aliased `p0`, `p1`, …; variables `$path0`, …,
    /// `$first`, and `$after0`, … for the page of each. A project's own fields come along, so a project that
    /// is not in the membership list (an extra repository) needs no request of its own.
    static func mergeRequests(count: Int) -> String {
        let indices = 0..<max(count, 1)
        let variables =
            (indices.map { "$path\($0): ID!" } + ["$first: Int!"] + indices.map { "$after\($0): String" })
            .joined(separator: ", ")
        let projects = indices.map { index in
            """
              p\(index): project(fullPath: $path\(index)) {
                fullPath
                webUrl
                archived
                isForked
                mergeRequests(state: opened, first: $first, after: $after\(index)) {
                  pageInfo { hasNextPage endCursor }
                  nodes {
            \(mergeRequestFields)
                  }
                }
              }
            """
        }
        return """
            query MergeRequests(\(variables)) {
            \(projects.joined(separator: "\n"))
            }
            """
    }

    private static let mergeRequestFields = """
                iid
                title
                description
                webUrl
                createdAt
                updatedAt
                draft
                sourceBranch
                sourceProjectId
                targetProjectId
                author { username }
                labels(first: 30) { nodes { title } }
                headPipeline { status }
                approved
                approvedBy(first: 20) { nodes { username } }
                conflicts
                detailedMergeStatus
                reviewers(first: 20) { nodes { username mergeRequestInteraction { reviewState } } }
        """

    /// The notes of merge requests of one project, where an agent leaves its status note. Only sent for
    /// agent-prepared merge requests from the project itself. The newest notes are read, so a status note
    /// posted late is still found.
    static let notes = """
        query Notes($path: ID!, $iids: [String!]!, $first: Int!) {
          project(fullPath: $path) {
            mergeRequests(iids: $iids, first: $first) {
              nodes {
                iid
                notes(last: 100) { nodes { author { username } body updatedAt system } }
              }
            }
          }
        }
        """
}
