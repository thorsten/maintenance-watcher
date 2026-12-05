import Foundation
import MaintenanceCore

/// Runs the checks of one account. It changes nothing on the hosting platform and nothing in the settings; the
/// one thing it can write is the copy of an old keychain entry to the new one when the token is resolved (the
/// take-over).
struct DiagnosticsRunner: Sendable {
    /// Knows the account, its `gh` and its own token.
    var resolver: CredentialResolver
    /// What the account is called in the report: its name with "include names", otherwise "Account 2". Without
    /// names it also stands for the host in the details, which never print a host or a login then.
    var title: String
    var adapter: any PlatformAdapter
    var scope: Scope
    var ignoreList: IgnoreList
    var includeNames: Bool
    var lastError: AdapterError?
    var strings: Strings
    /// The time the reset of the request budget is counted from. Tests move it.
    var now: @Sendable () -> Date = { Date() }

    private var host: String { resolver.account.host }
    /// How the details name the host.
    private var hostName: String { includeNames ? host : title }
    private var credentialSource: AppSettings.CredentialSource { resolver.account.credentialSource }
    private var cli: GitHubCLI { resolver.cli }
    private var isAzureDevOps: Bool { resolver.account.knownPlatform == .azureDevOps }

    /// What the checks of one account found.
    struct Outcome: Sendable {
        var checks: [DiagnosticCheck]
        /// Whether the token can write, as the refresh of this run reported it; nil when it did not say.
        var tokenCanWrite: Bool?
    }

    func run() async -> [DiagnosticCheck] {
        await examine().checks
    }

    func examine() async -> Outcome {
        var checks: [DiagnosticCheck] = []
        // Only an account that may use `gh` has a check for it; the others have no such line.
        if resolver.account.usesCLI { checks.append(await cliCheck()) }

        let origin = try? await resolver.resolve().origin
        var account: AccountInfo?
        var authError: AdapterError?
        if origin != nil {
            do {
                account = try await adapter.checkAuth()
            } catch let error as AdapterError {
                authError = error
            } catch {
                authError = .unexpected("")
            }
        }
        checks.append(tokenCheck(origin: origin, account: account, error: authError))
        checks.append(hostCheck(origin: origin, account: account, error: authError))

        // The list and what the refresh found out come from this run's own refresh, never from another one.
        var updates: [UpdatePullRequest]?
        var details: RefreshDiagnostics?
        var refreshError: AdapterError?
        if account != nil {
            do {
                let result = try await adapter.refresh(in: scope)
                updates = result.updates
                details = result.diagnostics
            } catch let error as AdapterError {
                refreshError = error
            } catch {
                refreshError = .unexpected("")
            }
        }
        checks += refreshChecks(updates: updates, details: details)
        checks.append(await rateLimitCheck())
        checks += permissionChecks(details: details)
        checks.append(lastErrorCheck(refreshError ?? authError ?? lastError))
        return Outcome(checks: checks, tokenCanWrite: details?.tokenCanWrite)
    }

    /// The checks of every account at the same time; the blocks keep the order of `runners`.
    static func report(runners: [DiagnosticsRunner], general: GeneralChecks) async -> DiagnosticsReport {
        let results = await withTaskGroup(of: (Int, Outcome).self) { group in
            for (index, runner) in runners.enumerated() {
                group.addTask { (index, await runner.examine()) }
            }
            var results = [Outcome](repeating: Outcome(checks: []), count: runners.count)
            for await (index, outcome) in group {
                results[index] = outcome
            }
            return results
        }
        let blocks = zip(runners, results).map { runner, outcome in
            DiagnosticsReport.AccountBlock(
                id: runner.resolver.account.id, title: runner.title, checks: outcome.checks,
                tokenCanWrite: outcome.tokenCanWrite)
        }
        return DiagnosticsReport(accounts: blocks, general: general.checks())
    }

    // MARK: Checks

    private func cliCheck() async -> DiagnosticCheck {
        let title = strings(.diagCli)
        if credentialSource == .token {
            return DiagnosticCheck(title: title, result: .info, detail: strings(.diagCliUnused))
        }
        guard cli.executableURL != nil else {
            return DiagnosticCheck(title: title, result: .fail, detail: strings(.diagCliMissing))
        }
        let loggedIn = (try? await cli.token(host: host, login: resolver.account.login)) != nil
        return DiagnosticCheck(
            title: title, result: loggedIn ? .pass : .fail,
            detail: strings(loggedIn ? .diagCliOk : .diagCliLoggedOut)
        )
    }

    private func tokenCheck(
        origin: CredentialResolver.Origin?, account: AccountInfo?, error: AdapterError?
    ) -> DiagnosticCheck {
        let title = strings(.diagToken)
        guard let origin else { return DiagnosticCheck(title: title, result: .fail, detail: strings(.diagTokenNone)) }
        if let account {
            let fromCLI = origin == .githubCLI
            let detail =
                includeNames
                ? strings(
                    fromCLI ? .diagTokenCli : .diagTokenOwn, account.shownName(on: resolver.account.knownPlatform))
                : strings(fromCLI ? .diagTokenCliAnonymous : .diagTokenOwnAnonymous)
            return DiagnosticCheck(title: title, result: .pass, detail: detail)
        }
        if error == .auth {
            return DiagnosticCheck(title: title, result: .fail, detail: strings(.diagTokenInvalid))
        }
        return DiagnosticCheck(title: title, result: .info, detail: strings(.diagNotRun))
    }

    private func hostCheck(
        origin: CredentialResolver.Origin?, account: AccountInfo?, error: AdapterError?
    ) -> DiagnosticCheck {
        let title = strings(.diagHost)
        if origin == nil {
            return DiagnosticCheck(title: title, result: .info, detail: strings(.diagHostUnknown, hostName))
        }
        // Any answer from the platform, even a refusal, proves that it can be reached.
        let reachable = account != nil || (error != nil && error != .network)
        return DiagnosticCheck(
            title: title, result: reachable ? .pass : .fail,
            detail: strings(reachable ? .diagHostOk : .diagHostFailed, hostName)
        )
    }

    private func refreshChecks(updates: [UpdatePullRequest]?, details: RefreshDiagnostics?) -> [DiagnosticCheck] {
        guard let updates else {
            return [.diagOwners, .diagRepositories, .diagPullRequests].map {
                DiagnosticCheck(title: strings($0), result: .info, detail: strings(.diagNotRun))
            }
        }
        var checks: [DiagnosticCheck] = []
        if let details {
            let names = includeNames && !details.owners.isEmpty ? ": " + details.owners.joined(separator: ", ") : ""
            // GitHub always has the account's own owner, so none is a failure. On a platform without that report an
            // account that is a member of no project searches no owner, and that is no error.
            let ownerResult: DiagnosticCheck.Result =
                !details.owners.isEmpty ? .pass : resolver.account.reportsAlertsAndRights ? .fail : .info
            checks.append(
                DiagnosticCheck(
                    title: strings(.diagOwners), result: ownerResult,
                    detail: strings(.diagOwnersCount, details.owners.count) + names
                )
            )
        } else {
            checks.append(
                DiagnosticCheck(title: strings(.diagOwners), result: .info, detail: strings(.diagUnavailable)))
        }

        let repositories = Set(updates.map(\.repository.fullName)).sorted()
        let names = includeNames && !repositories.isEmpty ? ": " + repositories.joined(separator: ", ") : ""
        checks.append(
            DiagnosticCheck(
                title: strings(.diagRepositories), result: .info,
                detail: strings(.diagRepositoriesCount, repositories.count) + names
            )
        )

        let fetched = details?.fetchedPullRequests ?? updates.count
        var detail = strings(.diagPullRequestsCount, fetched, updates.count, details?.skippedPullRequests ?? 0)
        let hidden = updates.count - ignoreList.visible(updates).count
        if hidden > 0 {
            detail += "; " + strings(.diagPullRequestsHidden, hidden)
        }
        checks.append(DiagnosticCheck(title: strings(.diagPullRequests), result: .pass, detail: detail))
        if let requests = requestCheck(details) { checks.append(requests) }
        return checks
    }

    /// The requests of the refresh and the repositories they read, so a heavy account is visible. Only an
    /// adapter that counts the repositories it read gets the line; it carries no name.
    private func requestCheck(_ details: RefreshDiagnostics?) -> DiagnosticCheck? {
        guard let details, let read = details.repositoriesRead else { return nil }
        return DiagnosticCheck(
            title: strings(.diagRequests), result: .info,
            detail: strings(
                isAzureDevOps ? .diagRequestsCountRepositories : .diagRequestsCount, details.requestCount, read))
    }

    private func rateLimitCheck() async -> DiagnosticCheck {
        let title = strings(.diagRateLimit)
        guard let status = await (adapter as? any RateLimitReporting)?.rateLimitStatus() else {
            if isAzureDevOps {
                return DiagnosticCheck(title: title, result: .info, detail: strings(.diagBudgetNotReportedYet))
            }
            if !resolver.account.reportsAlertsAndRights {
                return DiagnosticCheck(title: title, result: .info, detail: strings(.diagRateLimitNotReported))
            }
            return DiagnosticCheck(title: title, result: .info, detail: strings(.diagUnavailable))
        }
        return DiagnosticCheck(
            title: title, result: status.isLow ? .fail : .pass, detail: budgetText(status)
        )
    }

    /// What is left of the budget and the whole minutes (rounded up, never below 0) until the platform resets it.
    private func budgetText(_ status: RateLimitStatus) -> String {
        // A time a platform sent: bounded before the conversion, which traps on a value no Int holds.
        let left = (status.resetAt.timeIntervalSince(now()) / 60).rounded(.up)
        let minutes = left.isFinite ? Int(min(max(left, 0), 525_600)) : 0
        return strings(.diagRateLimitCountReset, status.remaining, status.limit, minutes)
    }

    /// Level 2 of the agent convention: how many agent pull requests carry a status comment.
    private func agentChecks(details: RefreshDiagnostics) -> [DiagnosticCheck] {
        if details.agentCommentsReadable == false {
            return [DiagnosticCheck(title: strings(.diagAgent), result: .fail, detail: strings(.diagAgentFailed))]
        }
        guard details.agentPullRequests > 0 else { return [] }
        let detail = strings(.diagAgentCount, details.agentStatusComments, details.agentPullRequests)
        return [DiagnosticCheck(title: strings(.diagAgent), result: .info, detail: detail)]
    }

    private func permissionChecks(details: RefreshDiagnostics?) -> [DiagnosticCheck] {
        guard let details else { return [] }
        var checks: [DiagnosticCheck] = []
        let reportsRights = resolver.account.reportsAlertsAndRights
        switch details.securityAlertsReadable {
        case true?:
            checks.append(DiagnosticCheck(title: strings(.diagAlerts), result: .pass, detail: strings(.diagAlertsOk)))
        case false?:
            checks.append(
                DiagnosticCheck(title: strings(.diagAlerts), result: .fail, detail: strings(.diagAlertsFailed)))
        case nil:
            let detail = strings(reportsRights ? .diagAlertsNone : noAlertsText)
            checks.append(DiagnosticCheck(title: strings(.diagAlerts), result: .info, detail: detail))
        }
        checks += agentChecks(details: details)
        let permission: L10n
        switch details.tokenCanWrite {
        case true?: permission = .diagPermissionsWrite
        case false?: permission = .diagPermissionsReadOnly
        case nil: permission = reportsRights ? .diagPermissionsUnknown : unknownPermissionText
        }
        checks.append(DiagnosticCheck(title: strings(.diagPermissions), result: .info, detail: strings(permission)))
        if let partial = partialCheck(details.partialErrors) { checks.append(partial) }
        return checks
    }

    /// How a platform without linked alerts says that security updates come from the title and the label.
    private var noAlertsText: L10n { isAzureDevOps ? .diagSecurityAzureDevOps : .diagSecurityTitleAndLabel }

    /// What a platform that does not report the rights of the token says about them.
    private var unknownPermissionText: L10n {
        isAzureDevOps ? .diagPermissionsAzureDevOps : .diagPermissionsGitLab
    }

    private func partialCheck(_ errors: [String]) -> DiagnosticCheck? {
        guard !errors.isEmpty else { return nil }
        // The messages can name organisations or projects; only their number is always shown.
        let detail: String
        if resolver.account.reportsAlertsAndRights {
            let names = includeNames ? ": " + errors.joined(separator: " | ") : ""
            detail = strings(.diagPartialCount, errors.count) + names
        } else {
            let names = includeNames ? " " + errors.joined(separator: " | ") : ""
            detail = "\(errors.count): " + strings(.diagPartialErrorsGeneric) + names
        }
        return DiagnosticCheck(title: strings(.diagPartial), result: .fail, detail: detail)
    }

    private func lastErrorCheck(_ error: AdapterError?) -> DiagnosticCheck {
        guard let error else {
            return DiagnosticCheck(title: strings(.diagLastError), result: .pass, detail: strings(.diagLastErrorNone))
        }
        // A server message can name a repository, so it needs the opt-in like every other name.
        let detail: String
        if case .unexpected = error, !includeNames {
            detail = LogEvent.name(of: error)
        } else {
            detail = error.message(strings, usesCLI: resolver.account.usesCLI)
        }
        return DiagnosticCheck(title: strings(.diagLastError), result: .fail, detail: detail)
    }
}
