import AzureDevOpsAdapter
import Foundation
import GitHubAdapter
import GitLabAdapter
import MaintenanceCore

/// Builds the adapter of one account. The only place that knows which adapter belongs to which platform.
enum AdapterFactory {
    /// What the platform's adapter says about setting up an account on it: its host, its login, the form of its
    /// repository paths and what it reports. The app asks here and keeps no such knowledge of its own.
    static func rules(for platform: Platform) -> AccountRules {
        switch platform {
        case .gitHub: GitHubAdapter.accountRules
        case .gitLab: GitLabAdapter.accountRules
        case .azureDevOps: AzureDevOpsAdapter.accountRules
        }
    }

    /// The adapter for the account's platform, with the account's host, its own token and the classification
    /// rules of the settings. An account of another platform gets the GitHub adapter, as before; such an account
    /// is not usable and is never asked for one.
    @MainActor
    static func adapter(
        for account: AppSettings.Account, settings: AppSettings, resolver: CredentialResolver, session: URLSession
    ) -> any PlatformAdapter {
        switch account.knownPlatform {
        case .gitLab:
            return GitLabAdapter(
                host: account.host, tokenProvider: { try await resolver.token() },
                rules: settings.classificationRules, session: session
            )
        case .azureDevOps:
            return AzureDevOpsAdapter(
                organization: account.login, tokenProvider: { try await resolver.token() },
                rules: settings.classificationRules, session: session
            )
        default:
            // Only this platform can take its token from `gh`; the memo keeps the requests of one refresh from
            // starting `gh` once each. A token from the keychain is read every time.
            let memo = TokenMemo {
                let found = try await resolver.resolve()
                return (found.token, found.origin == .githubCLI)
            }
            return GitHubAdapter(
                host: account.host, tokenProvider: { try await memo.token() },
                rules: settings.classificationRules, session: session
            )
        }
    }
}
