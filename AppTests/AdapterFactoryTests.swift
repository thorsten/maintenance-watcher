import Foundation
import GitHubAdapter
import GitLabAdapter
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@MainActor
@Suite("The adapter of an account")
struct AdapterFactoryTests {
    private let tokens = MemoryTokenStore()

    private func adapter(for account: AppSettings.Account, settings: AppSettings = AppSettings()) -> any PlatformAdapter
    {
        AdapterFactory.adapter(
            for: account, settings: settings,
            resolver: CredentialResolver(account: account, cli: GitHubCLI(locations: []), store: tokens),
            session: URLSession(configuration: .ephemeral)
        )
    }

    @Test("a GitHub account gets the GitHub adapter with the settings' rules")
    func gitHub() throws {
        var settings = AppSettings()
        settings.agent.label = "bot-made"
        let account = AppSettings.Account(id: AccountID("gh"), host: "ghe.example.com")

        let built = try #require(adapter(for: account, settings: settings) as? GitHubAdapter)

        #expect(built.host == "ghe.example.com")
        #expect(built.rules == settings.classificationRules)
    }

    @Test("a GitLab account gets the GitLab adapter with its host and the settings' rules")
    func gitLab() throws {
        var settings = AppSettings()
        settings.agent.label = "bot-made"
        settings.agent.branchPrefix = "bot/"
        let account = AppSettings.Account(id: AccountID("lab"), platform: "GitLab", host: "gitlab.example.com")

        let built = try #require(adapter(for: account, settings: settings) as? GitLabAdapter)

        #expect(built.host == "gitlab.example.com")
        #expect(built.rules == settings.classificationRules)
        #expect(built.platform == .gitLab)
    }
}
