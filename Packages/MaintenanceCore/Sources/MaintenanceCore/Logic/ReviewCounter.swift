/// The menu bar counter (F5): pull requests that are open, not draft and not yet approved by the owner,
/// regardless of CI status.
///
/// Every pull request in the model is open, so only the draft flag and the review state decide.
public enum ReviewCounter {
    public static func needsReview(_ pullRequest: UpdatePullRequest) -> Bool {
        !pullRequest.isDraft && pullRequest.review != .approved
    }

    public static func count(_ pullRequests: [UpdatePullRequest]) -> Int {
        pullRequests.count(where: needsReview)
    }
}
