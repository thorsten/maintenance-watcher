import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

extension AppControllerTests {
    @Test("diagnostics number the accounts in use like the log: an unknown platform does not count")
    func diagnosticsNumbering() async {
        var stored = AppSettings()
        stored.general.language = .en
        stored.accounts = [
            AppSettings.Account(id: AccountID("azure"), platform: "azure", host: "dev.example.com"),
            AppSettings.Account(id: AccountID("first"), host: "github.com", login: "one"),
            AppSettings.Account(id: AccountID("second"), host: "ghe.example.com", login: "two"),
        ]
        store.save(stored)
        factory.adapters[AccountID("first")] = ScriptedAdapter(results: [.failure(.network)])
        let controller = makeController()
        await controller.model.refresh()

        await controller.runDiagnostics()

        #expect(controller.report?.accounts.map(\.title) == ["Account 1", "Account 2"])
        #expect(controller.report?.accounts.map(\.id) == [AccountID("first"), AccountID("second")])
        #expect(logger.events.contains(.refreshFailed(account: 1, .network)))
        #expect(controller.report?.accounts.first?.checks.last?.result == .fail)
    }

    @Test("with names the blocks carry host and login, and the token can write when any account's can")
    func diagnosticsNamesAndWrite() async {
        var stored = AppSettings()
        stored.general.diagnosticsIncludeNames = true
        stored.accounts = [
            AppSettings.Account(id: AccountID("first"), host: "github.com", login: "one"),
            AppSettings.Account(id: AccountID("second"), host: "ghe.example.com", login: "two"),
        ]
        store.save(stored)
        var writing = RefreshDiagnostics()
        writing.tokenCanWrite = true
        factory.adapters[AccountID("second")] = ExplainingAdapter(list: .success([]), details: writing)
        let controller = makeController()
        await controller.model.refresh()

        await controller.runDiagnostics()

        #expect(controller.report?.accounts.map(\.title) == ["github.com (one)", "ghe.example.com (two)"])
        #expect(controller.tokenCanWrite == true)
    }

    @Test("switching the names in the report on or off on Save drops the report; another change keeps it")
    func namesSwitchDropsReport() async {
        var stored = AppSettings()
        stored.accounts = [AppSettings.Account(id: AccountID("first"), host: "github.com", login: "one")]
        store.save(stored)
        let controller = makeController()
        await controller.model.refresh()
        await controller.runDiagnostics()
        #expect(controller.report != nil)

        controller.beginSettings()
        controller.settingsDraft?.refresh.intervalMinutes = 30
        #expect(controller.saveSettings().saved)
        #expect(controller.report != nil)

        controller.beginSettings()
        controller.settingsDraft?.general.diagnosticsIncludeNames = true
        #expect(controller.saveSettings().saved)
        #expect(controller.report == nil)
    }
}
