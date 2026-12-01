import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// A host is part of every pull request's id, so the settings hold it in one form: trimmed and in lower case.
extension AppControllerTests {
    private var work: AccountID { AccountID("work") }

    @Test("a host is kept in lower case, however it is written")
    func hostLowerCase() throws {
        let decoded = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"accounts":[{"id":"primary","host":" GitHub.com "}]}"#.utf8))
        #expect(decoded.accounts.map(\.host) == ["github.com"])
        let versionOne = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"schema_version":1,"account":{"host":"GHE.Example.com"}}"#.utf8))
        #expect(versionOne.accounts.map(\.host) == ["ghe.example.com"])

        let controller = makeController()
        let added = AccountID("added-1")
        #expect(controller.addAccount(host: "GHE.Example.com", login: "") == .added(added))
        #expect(controller.settingsAccount(added)?.host == "ghe.example.com")

        #expect(controller.updateAccount(added) { $0.host = "Ghe2.Example.COM" } == nil)
        #expect(controller.settingsAccount(added)?.host == "ghe2.example.com")

        var draft = controller.settings
        draft.accounts[1].host = "Ghe.Example.COM"
        controller.apply(draft)
        #expect(controller.settingsAccount(added)?.host == "ghe.example.com")

        let file = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(file.contains("ghe.example.com"))
        #expect(!file.lowercased().contains("ghe2"))
        #expect(!file.contains("Example"))
    }

    @Test("two accounts whose hosts differ only in case see a pull request once")
    func sharedPullRequestOnce() async throws {
        var stored = AppSettings()
        stored.accounts = [.default, AppSettings.Account(id: work, host: "GitHub.com", login: "work")]
        store.save(stored)
        let shared = try #require(MockData.pullRequests(now: testNow).first)
        // Each adapter stamps its account's host into what it lists, as the GitHub adapter does.
        factory.adapterForAccount = { account in MockAdapter(pullRequests: [shared.moved(to: account.host)]) }
        let controller = makeController()

        await controller.model.refresh()

        #expect(controller.model.visibleRows.count == 1)
        #expect(controller.model.totalCount == 1)
    }

    @Test("editing only the case of a host changes nothing")
    func hostCaseEditChangesNothing() async {
        var stored = AppSettings()
        stored.accounts = [.default, AppSettings.Account(id: work, host: "ghe.example.com", login: "work")]
        store.save(stored)
        factory.adapters[work] = MockAdapter(
            pullRequests: MockData.pullRequests(now: testNow).prefix(2).map { $0.moved(to: "ghe.example.com") })
        let controller = makeController()
        controller.saveToken("placeholder-token-for-test", for: work)
        await controller.model.refresh()
        let built = factory.builtAccounts

        var draft = controller.settings
        draft.accounts[1].host = "GHE.Example.com"

        #expect(!controller.apply(draft))
        #expect(controller.settingsAccount(work)?.host == "ghe.example.com")
        #expect(controller.model.states[work] != nil)
        #expect(controller.model.totalCount == 12)
        #expect(controller.hasToken(for: work))
        #expect(factory.builtAccounts == built)
    }
}
