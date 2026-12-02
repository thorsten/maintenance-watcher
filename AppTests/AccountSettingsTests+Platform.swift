import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// The spelling of an account's platform: one place names the platforms, and a hand-written case is tidied.
extension GitLabAccountSettingsTests {
    @Test("the stored names of the platforms come from one place and are what knownPlatform reads")
    func storedNames() {
        #expect(AppSettings.Account.platforms == [.gitHub, .gitLab, .azureDevOps])
        #expect(
            AppSettings.Account.platforms.map(AppSettings.Account.storedName(of:)) == [
                "github", "gitlab", "azuredevops",
            ])
        for platform in AppSettings.Account.platforms {
            let account = AppSettings.Account(
                id: AccountID("x"), platform: AppSettings.Account.storedName(of: platform))
            #expect(account.knownPlatform == platform)
        }
    }

    @Test("a known platform written in another case is stored in lower case; an unknown one keeps its spelling")
    func platformCase() throws {
        let settings = try JSONDecoder().decode(
            AppSettings.self,
            from: Data(
                """
                {"accounts":[{"id":"a","platform":"GitHub","host":"github.com"},
                             {"id":"b","platform":"GitLab","host":"gitlab.example.com"},
                             {"id":"c","platform":"BitBucket","host":"bitbucket.example.com"}]}
                """.utf8))

        #expect(settings.accounts.map(\.platform) == ["github", "gitlab", "BitBucket"])
        let typed = AppSettings.Account(id: AccountID("d"), platform: "GITLAB", host: "gitlab.example.com")
        #expect(typed.normalized.platform == "gitlab")
        #expect(AppSettings.Account(id: AccountID("e"), platform: "Azure").normalized.platform == "Azure")
    }

    @Test("a token saved while the platform was written with capitals is still found, and taken over")
    func tokenOfCapitalisedPlatform() {
        let store = MemoryTokenStore()
        let old = AppSettings.Account(id: AccountID("lab"), platform: "GitLab", host: "gitlab.example.com")
        store.save("placeholder-token-for-test", for: TokenKey(old))
        let account = old.normalized

        #expect(store.hasToken(for: TokenKey(account)))
        #expect(store.token(for: TokenKey(account)) == "placeholder-token-for-test")
        #expect(store.storedToken(for: TokenKey(account)) == "placeholder-token-for-test")
        #expect(TokenKey(old) == TokenKey(account))
    }

    @Test("an entry of another platform or account is not found through the case-blind match")
    func noOtherEntry() {
        let store = MemoryTokenStore()
        store.save(
            "placeholder-token-for-test",
            for: TokenKey(AppSettings.Account(id: AccountID("lab"), platform: "GitHub", host: "gitlab.example.com")))
        let gitLab = AppSettings.Account(id: AccountID("lab"), platform: "gitlab", host: "gitlab.example.com")
        let other = AppSettings.Account(id: AccountID("LAB"), platform: "github", host: "gitlab.example.com")

        #expect(!store.hasToken(for: TokenKey(gitLab)))
        #expect(store.token(for: TokenKey(gitLab)) == nil)
        #expect(!store.hasToken(for: TokenKey(other)))
    }
}
