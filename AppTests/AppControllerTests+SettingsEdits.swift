import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

/// Finds a fixed set of owners, as the platform's owner discovery would.
private struct OwnersAdapter: PlatformAdapter, OwnerDiscovering {
    let platform: Platform = .gitHub
    let owners: [String]

    func checkAuth() async throws -> AccountInfo { AccountInfo(login: "octocat") }
    func refresh(in scope: Scope) async throws -> RefreshResult {
        RefreshResult(updates: try await listUpdatePullRequests(in: scope))
    }

    func listUpdatePullRequests(in scope: Scope) async throws -> [UpdatePullRequest] { [] }
    func discoverOwners() async throws -> [String] { owners }
}

// What the panes of the settings window show and change. The views only bind to these.
extension AppControllerTests {
    private var work: AccountID { AccountID("work") }

    private func makeEditsController() -> AppController {
        var stored = AppSettings()
        stored.accounts = [.default, AppSettings.Account(id: work, host: "ghe.example.com", login: "work")]
        store.save(stored)
        return makeController()
    }

    @Test("the panes show the draft, and the saved settings while none is open")
    func editedSettings() {
        let controller = makeEditsController()
        #expect(controller.editedSettings == controller.settings)

        controller.beginSettings()
        controller.settingsDraft?.refresh.intervalMinutes = 30

        #expect(controller.editedSettings.refresh.intervalMinutes == 30)
        #expect(controller.settings.refresh.intervalMinutes != 30)
    }

    @Test("an edit goes into the draft and is dropped without one")
    func editDraft() {
        let controller = makeEditsController()
        let before = controller.settings

        controller.editDraft { $0.refresh.intervalMinutes = 30 }
        #expect(controller.settingsDraft == nil)
        #expect(controller.settings == before)

        controller.beginSettings()
        controller.editDraft { $0.refresh.intervalMinutes = 30 }
        #expect(controller.settingsDraft?.refresh.intervalMinutes == 30)
        #expect(controller.settings == before)
    }

    @Test("the edited account is the selected one of the draft")
    func editedAccount() {
        let controller = makeEditsController()
        controller.selectedAccount = work
        #expect(controller.editedAccount == controller.settings.accounts[1])

        controller.beginSettings()
        controller.editSelectedAccount { $0.login = "other" }

        #expect(controller.editedAccount.id == work)
        #expect(controller.editedAccount.login == "other")
    }

    @Test("the owners shown: the discovered ones, then those switched off and not discovered, without case")
    func ownerNames() async {
        factory.adapter = OwnersAdapter(owners: ["acme", "Widgets"])
        let controller = makeEditsController()
        await controller.loadOwners(for: .primary)
        controller.beginSettings()
        controller.editSelectedAccount { $0.scope.excludedOwners = ["ACME", "old-org", "widgets"] }

        #expect(controller.ownerNames == ["acme", "Widgets", "old-org"])
        #expect(!controller.isOwnerIncluded("acme"))
        #expect(!controller.isOwnerIncluded("Widgets"))
        #expect(!controller.isOwnerIncluded("old-org"))

        controller.selectedAccount = work
        #expect(controller.ownerNames.isEmpty)
    }

    @Test("an owner is switched on and off in the draft of the selected account, without case")
    func setOwnerInDraft() {
        let controller = makeEditsController()
        controller.beginSettings()
        controller.selectedAccount = work

        controller.setOwner("Acme", included: false)
        controller.setOwner("acme", included: false)
        controller.setOwner("widgets-inc", included: false)
        controller.setOwner("ACME", included: true)

        #expect(controller.settingsDraft?.accounts[1].scope.excludedOwners == ["widgets-inc"])
        #expect(controller.settingsDraft?.accounts[0].scope.excludedOwners == [])
        #expect(controller.isOwnerIncluded("acme"))
        #expect(!controller.isOwnerIncluded("Widgets-Inc"))
        #expect(controller.settings.accounts[1].scope.excludedOwners == [])
    }

    @Test("the offered intervals: the usual ones plus the one the draft holds, sorted, each once")
    func refreshIntervals() {
        let controller = makeEditsController()
        #expect(controller.refreshIntervals == [1, 2, 5, 10, 15, 30, 60])

        controller.beginSettings()
        controller.settingsDraft?.refresh.intervalMinutes = 7
        #expect(controller.refreshIntervals == [1, 2, 5, 7, 10, 15, 30, 60])

        controller.settingsDraft?.refresh.intervalMinutes = 90
        #expect(controller.refreshIntervals == [1, 2, 5, 10, 15, 30, 60, 90])

        controller.settingsDraft?.refresh.intervalMinutes = 15
        #expect(controller.refreshIntervals == [1, 2, 5, 10, 15, 30, 60])
    }

    @Test("the checks run on the applied settings: not while the name switch of the draft differs")
    func canRunDiagnostics() {
        let controller = makeEditsController()
        #expect(controller.canRunDiagnostics)

        controller.beginSettings()
        controller.settingsDraft?.general.diagnosticsIncludeNames.toggle()
        #expect(!controller.canRunDiagnostics)

        controller.settingsDraft?.general.diagnosticsIncludeNames.toggle()
        #expect(controller.canRunDiagnostics)
    }

    @Test("the connection test says why it is off: only while the edited account's connection differs")
    func connectionTestHint() {
        let controller = makeEditsController()
        controller.selectedAccount = work
        controller.beginSettings()
        #expect(controller.connectionTestHint == nil)

        controller.editSelectedAccount { $0.host = "ghe2.example.com" }
        #expect(controller.connectionTestHint == .accountTestNeedsSave)

        controller.editSelectedAccount { $0.host = "ghe.example.com" }
        #expect(controller.connectionTestHint == nil)
    }

    @Test("the diagnostics say why they are off: only while the name switch of the draft differs")
    func diagnosticsHint() {
        let controller = makeEditsController()
        controller.beginSettings()
        #expect(controller.diagnosticsHint == nil)

        controller.settingsDraft?.general.diagnosticsIncludeNames.toggle()
        #expect(controller.diagnosticsHint == .diagNeedsSave)

        controller.settingsDraft?.general.diagnosticsIncludeNames.toggle()
        #expect(controller.diagnosticsHint == nil)
    }

    @Test("removing an account says why it is off when one account is left")
    func removeAccountHint() {
        let controller = makeEditsController()
        #expect(controller.removeAccountHint == nil)

        _ = controller.removeAccount(work)
        #expect(controller.removeAccountHint == .accountRemoveLastOne)
    }

    @Test("a typed token can be saved unless it is blank or the host was edited")
    func canSaveDraftToken() {
        let controller = makeEditsController()
        controller.beginSettings()
        #expect(!controller.canSaveDraftToken)

        controller.draftToken = "   "
        #expect(!controller.canSaveDraftToken)

        controller.draftToken = "placeholder-token-for-test"
        #expect(controller.canSaveDraftToken)

        controller.editSelectedAccount { $0.host = "ghe2.example.com" }
        #expect(!controller.canSaveDraftToken)
    }

    // MARK: Changes from outside the draft

    private func infra() throws -> UpdatePullRequest {
        try #require(MockData.pullRequests(now: testNow).first { $0.repository.fullName == "acme/infra" })
    }

    @Test("ignoring a repository while a draft is open keeps the draft's edits and survives a save")
    func ignoreRepositoryWithEditedDraft() throws {
        let controller = makeEditsController()
        controller.beginSettings()
        controller.settingsDraft?.refresh.intervalMinutes = 30

        controller.ignoreRepository(of: try infra())

        var expected = controller.settings
        expected.refresh.intervalMinutes = 30
        #expect(controller.settingsDraft == expected)
        #expect(controller.hasUnsavedSettings)

        #expect(controller.saveSettings().saved)
        let saved = store.load().settings
        #expect(saved.refresh.intervalMinutes == 30)
        #expect(saved.scope.ignoredRepositories == ["acme/infra"])
    }

    @Test("ignoring a repository or a package while an untouched draft is open leaves nothing unsaved")
    func ignoreWithUntouchedDraft() throws {
        let controller = makeEditsController()
        controller.beginSettings()

        controller.ignoreRepository(of: try infra())
        controller.ignorePackage("vite")

        #expect(!controller.hasUnsavedSettings)
        #expect(controller.settingsDraft?.scope.ignoredRepositories == ["acme/infra"])
        #expect(controller.settingsDraft?.scope.ignoredPackages == ["vite"])
    }

    @Test("a filter set while a draft is open keeps the draft's edits and survives a save")
    func filterWithEditedDraft() {
        let controller = makeEditsController()
        let filter = ListFilter(securityOnly: true)
        controller.beginSettings()
        controller.settingsDraft?.refresh.intervalMinutes = 30

        controller.setFilter(filter)

        var expected = controller.settings
        expected.refresh.intervalMinutes = 30
        #expect(controller.settingsDraft == expected)
        #expect(controller.hasUnsavedSettings)

        #expect(controller.saveSettings().saved)
        let saved = store.load().settings
        #expect(saved.refresh.intervalMinutes == 30)
        #expect(saved.filters == filter)
    }

    @Test("a filter set while an untouched draft is open leaves nothing unsaved")
    func filterWithUntouchedDraft() {
        let controller = makeEditsController()
        controller.beginSettings()

        controller.setFilter(ListFilter(securityOnly: true))

        #expect(!controller.hasUnsavedSettings)
    }

    @Test("an account edited from outside keeps the draft's edits of that account")
    func updateAccountWithEditedDraft() {
        let controller = makeEditsController()
        controller.beginSettings()
        controller.settingsDraft?.accounts[1].scope.includeForks = true

        #expect(controller.updateAccount(work) { $0.login = "other" } == nil)

        #expect(controller.settingsDraft?.accounts[1].login == "other")
        #expect(controller.settingsDraft?.accounts[1].scope.includeForks == true)
    }
}
