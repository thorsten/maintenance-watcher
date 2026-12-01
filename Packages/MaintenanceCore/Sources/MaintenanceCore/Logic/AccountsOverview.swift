import Foundation

/// The lists of all accounts merged into the one list the app shows.
///
/// A pull request that several accounts can see appears once. Pure: the same input gives the same result.
public struct AccountsOverview: Hashable, Sendable {
    public struct Failure: Hashable, Sendable {
        public let account: AccountID
        public let error: AdapterError
        /// `fetchedAt` of the kept list; nil when there is none.
        public let listFrom: Date?

        public init(account: AccountID, error: AdapterError, listFrom: Date?) {
            self.account = account
            self.error = error
            self.listFrom = listFrom
        }
    }

    public let pullRequests: [UpdatePullRequest]
    public let failures: [Failure]
    /// The time of the stalest list among the accounts that have one.
    public let oldestFetch: Date?
    /// Pull requests of accounts that delivered their first list in this pass. They are recorded
    /// without a notification.
    public let firstSeen: Set<PullRequestID>

    /// - Parameters:
    ///   - order: The accounts as configured; states of accounts not in `order` are ignored.
    ///   - states: The state of each account after this pass.
    ///   - previous: The states before this pass; an account with no `fetchedAt` there and one now is "first".
    ///
    /// A pull request several accounts have shows the copy of the account with the newest `fetchedAt`, on
    /// equal times the one earlier in `order`. It counts as approved when any copy is approved. It keeps the
    /// position of its first appearance in account order.
    public init(
        order: [AccountID],
        states: [AccountID: AccountState],
        previous: [AccountID: AccountState] = [:]
    ) {
        var kept: [PullRequestID: (pullRequest: UpdatePullRequest, fetchedAt: Date?)] = [:]
        var approved: Set<PullRequestID> = []
        var positions: [PullRequestID] = []
        var failures: [Failure] = []
        var fetches: [Date] = []
        var firstSeen: Set<PullRequestID> = []

        for account in order {
            guard let state = states[account] else { continue }
            if let error = state.error {
                failures.append(Failure(account: account, error: error, listFrom: state.fetchedAt))
            }
            if let fetchedAt = state.fetchedAt {
                fetches.append(fetchedAt)
                if previous[account]?.fetchedAt == nil {
                    firstSeen.formUnion(state.pullRequests.map(\.id))
                }
            }
            for pullRequest in state.pullRequests {
                if pullRequest.review == .approved { approved.insert(pullRequest.id) }
                guard let current = kept[pullRequest.id] else {
                    positions.append(pullRequest.id)
                    kept[pullRequest.id] = (pullRequest, state.fetchedAt)
                    continue
                }
                // Strictly newer wins; a tie stays with the earlier account.
                if Self.isNewer(state.fetchedAt, than: current.fetchedAt) {
                    kept[pullRequest.id] = (pullRequest, state.fetchedAt)
                }
            }
        }

        self.pullRequests = positions.compactMap { id in
            guard let copy = kept[id]?.pullRequest else { return nil }
            return approved.contains(id) && copy.review != .approved ? copy.with(review: .approved) : copy
        }
        self.failures = failures
        self.oldestFetch = fetches.min()
        self.firstSeen = firstSeen
    }

    private static func isNewer(_ date: Date?, than other: Date?) -> Bool {
        switch (date, other) {
        case (let date?, let other?): date > other
        case (.some, nil): true
        case (nil, _): false
        }
    }
}
