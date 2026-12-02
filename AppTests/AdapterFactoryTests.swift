import AzureDevOpsAdapter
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

    @Test("an Azure DevOps account gets the adapter of its organisation and never starts gh")
    func azureDevOps() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("gh-stub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let marker = directory.appendingPathComponent("started")
        let stub = directory.appendingPathComponent("gh")
        try "#!/bin/sh\ntouch '\(marker.path)'\necho placeholder-from-cli\n".write(
            to: stub, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
        var settings = AppSettings()
        settings.agent.label = "bot-made"
        var account = AppSettings.Account(
            id: AccountID("ado"), platform: "azuredevops", host: "dev.azure.com", login: "contoso")
        account.credentialSource = .automatic
        let built = try #require(
            AdapterFactory.adapter(
                for: account, settings: settings,
                resolver: CredentialResolver(account: account, cli: GitHubCLI(locations: [stub.path]), store: tokens),
                session: URLSession(configuration: .ephemeral)) as? AzureDevOpsAdapter)

        #expect(built.organization == "contoso")
        #expect(built.rules == settings.classificationRules)
        #expect(built.platform == .azureDevOps)
        // No keychain token: the token provider fails with `.auth` before a request leaves, and without `gh`.
        await #expect(throws: AdapterError.auth) { try await built.checkAuth() }
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }
}
