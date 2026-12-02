import Foundation

/// The requests of the adapter, as `docs/AZURE-DEVOPS-REQUESTS.md` records them. Every one is a GET.
enum Endpoints {
    private static let version = URLQueryItem(name: "api-version", value: "7.1")
    /// The preview version of the policy evaluations, and (unconfirmed, a third-party report) of the identity.
    private static let previewVersion = URLQueryItem(name: "api-version", value: "7.1-preview.1")

    /// UNCONFIRMED: the reference has no page for `connectionData`; the owner's check (a) decides.
    static func identity() -> Endpoint {
        Endpoint(path: ["_apis", "connectionData"], query: [previewVersion])
    }

    static func repositories() -> Endpoint {
        Endpoint(path: ["_apis", "git", "repositories"], query: [version])
    }

    /// One page of the active pull requests of a project.
    static func pullRequests(project: String, top: Int, skip: Int) -> Endpoint {
        Endpoint(
            path: [project, "_apis", "git", "pullrequests"],
            query: [
                URLQueryItem(name: "searchCriteria.status", value: "active"),
                URLQueryItem(name: "$top", value: String(top)),
                URLQueryItem(name: "$skip", value: String(skip)),
                version,
            ])
    }

    /// UNCONFIRMED: that the single pull request carries the full description and the labels.
    static func pullRequest(project: String, repositoryID: String, id: Int) -> Endpoint {
        Endpoint(
            path: [project, "_apis", "git", "repositories", repositoryID, "pullrequests", String(id)],
            query: [version])
    }

    /// `projectID` is the project's id (a UUID), which the artifact id needs.
    static func policyEvaluations(projectID: String, pullRequestID: Int) -> Endpoint {
        Endpoint(
            path: [projectID, "_apis", "policy", "evaluations"],
            query: [
                URLQueryItem(
                    name: "artifactId", value: "vstfs:///CodeReview/CodeReviewId/\(projectID)/\(pullRequestID)"),
                previewVersion,
            ])
    }

    static func threads(project: String, repositoryID: String, id: Int) -> Endpoint {
        Endpoint(
            path: [project, "_apis", "git", "repositories", repositoryID, "pullRequests", String(id), "threads"],
            query: [version])
    }

    /// The path templates, spelled as the URL templates of the documentation, without organisation and query.
    static let all: [String] = [
        "_apis/connectionData",
        "_apis/git/repositories",
        "{project}/_apis/git/pullrequests",
        "{project}/_apis/git/repositories/{repositoryId}/pullrequests/{pullRequestId}",
        "{project}/_apis/policy/evaluations",
        "{project}/_apis/git/repositories/{repositoryId}/pullRequests/{pullRequestId}/threads",
    ]
}
