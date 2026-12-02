import Foundation
import MaintenanceCore

// What the model answers from the configured accounts: names, the schedule, and which links it opens.
extension PullRequestListModel {
    /// The name of a configured account, as the owner sees it.
    func displayName(of account: AccountID) -> String? {
        accounts.first { $0.id == account }?.displayName
    }

    /// The popover's line for an account whose last refresh failed, named and worded for that account.
    func failureLine(_ failure: AccountsOverview.Failure, now: Date = Date()) -> String {
        let account = accounts.first { $0.id == failure.account }
        return failure.line(
            name: account?.displayName ?? failure.account.rawValue, usesCLI: account?.usesCLI ?? true,
            strings: strings, now: now)
    }

    // MARK: Schedule

    /// The states of the configured accounts, in account order; an account without one counts as new.
    private var orderedStates: [AccountState] {
        accounts.map { states[$0.id] ?? AccountState() }
    }

    /// Seconds until the next scheduled refresh (F8), stretched while every account is low on budget.
    var nextRefreshDelay: TimeInterval {
        RefreshPolicy.delay(interval: refreshInterval, accounts: orderedStates, now: now())
    }

    var isScheduleStretched: Bool {
        RefreshPolicy.isStretched(interval: refreshInterval, accounts: orderedStates, now: now())
    }

    // MARK: Links

    /// True when the policy allows `url` on the host of any configured account, and under that account's path
    /// prefix when it has one.
    func allowsLink(_ url: URL) -> Bool {
        accounts.contains { LinkPolicy.allows(url, host: $0.host, firstPathSegment: $0.linkPathPrefix) }
    }

    /// True when the pull request's repository is on the host of a configured account and its link is allowed
    /// on that same host; a link to another configured host is not. An account with a path prefix (the
    /// organisation of Azure DevOps) is matched by the first part of the repository's owner, and the link must
    /// start with that prefix.
    func allowsLink(of pullRequest: UpdatePullRequest) -> Bool {
        let host = pullRequest.repository.host.lowercased()
        let owner = pullRequest.repository.owner.split(separator: "/", maxSplits: 1).first.map(String.init)
        return accounts.contains { account in
            guard account.host.lowercased() == host else { return false }
            guard let prefix = account.linkPathPrefix else {
                return LinkPolicy.allows(pullRequest.webURL, host: host)
            }
            return owner?.lowercased() == prefix.lowercased()
                && LinkPolicy.allows(pullRequest.webURL, host: host, firstPathSegment: prefix)
        }
    }

    /// Opens a link from a notification, if the policy allows it.
    func open(_ url: URL) {
        guard allowsLink(url) else { return }
        links.open(url)
    }

    /// Opens the pull request in the default browser. Returns false when its link is not an `https`
    /// address on its own repository's host, or that host is not one of a configured account; such a link is
    /// never opened.
    @discardableResult
    func open(_ pullRequest: UpdatePullRequest) -> Bool {
        guard allowsLink(of: pullRequest) else { return false }
        links.open(pullRequest.webURL)
        return true
    }

    @discardableResult
    func openSelection() -> Bool {
        guard let pullRequest = visibleRows.first(where: { $0.id == selection }) else { return false }
        return open(pullRequest)
    }

    @discardableResult
    func copyLink(of pullRequest: UpdatePullRequest) -> Bool {
        guard allowsLink(of: pullRequest) else { return false }
        links.copy(pullRequest.webURL)
        return true
    }
}
