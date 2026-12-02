import AzureDevOpsAdapter
import Foundation
import GitHubAdapter
import GitLabAdapter
import MaintenanceCore

/// Builds the adapter of one account. The only place that knows which adapter belongs to which platform.
enum AdapterFactory {
    /// The adapter for the account's platform, with the account's host, its own token and the classification
    /// rules of the settings. An account of another platform gets the GitHub adapter, as before; such an account
    /// is not usable and is never asked for one.
    @MainActor
    static func adapter(
        for account: AppSettings.Account, settings: AppSettings, resolver: CredentialResolver, session: URLSession
    ) -> any PlatformAdapter {
        switch account.knownPlatform {
        case .gitLab:
            GitLabAdapter(
                host: account.host, tokenProvider: { try await resolver.token() },
                rules: settings.classificationRules, session: session
            )
        case .azureDevOps:
            AzureDevOpsAdapter(
                organization: account.login, tokenProvider: { try await resolver.token() },
                rules: settings.classificationRules, session: session
            )
        default:
            GitHubAdapter(
                host: account.host, tokenProvider: { try await resolver.token() },
                rules: settings.classificationRules, session: session
            )
        }
    }
}
