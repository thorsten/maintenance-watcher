import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// An account's list belongs to its identity: platform, host and login, without case.
extension AccountListModelTests {
    @Test("a list dropped for a changed host does not come back from the cache")
    func droppedListLeavesCache() async {
        let cache = MemoryCache()
        let first = account("a", adapter: MockAdapter(now: testNow))
        let model = makeModel(
            [first, account("b", host: "ghe.example.com", adapter: MockAdapter(pullRequests: enterprise))],
            cache: cache)
        await model.refresh()

        let moved = [first, account("b", host: "ghe2.example.com", adapter: MockAdapter.failing(.auth))]
        model.reconfigure(accounts: moved)
        let restarted = makeModel(moved, cache: cache)

        #expect(rows(on: "ghe.example.com", of: restarted).isEmpty)
        #expect(restarted.states[second] == nil)
    }

    @Test("changing only the login drops the account's list")
    func loginChangeDropsList() async {
        let first = account("a", adapter: MockAdapter(now: testNow))
        let enterpriseAdapter = MockAdapter(pullRequests: enterprise)
        let model = makeModel([
            first, account("b", host: "ghe.example.com", login: "work", adapter: enterpriseAdapter),
        ])
        await model.refresh()

        model.reconfigure(accounts: [
            first, account("b", host: "ghe.example.com", login: "other", adapter: enterpriseAdapter),
        ])

        #expect(rows(on: "ghe.example.com", of: model).isEmpty)
        #expect(model.states[second] == nil)
    }

    @Test("a list fetched with the old login is not kept after the login changed")
    func loginChangedInFlight() async {
        let first = account("a", adapter: MockAdapter(now: testNow))
        let switchable = SwitchableAdapter(enterprise)
        let model = makeModel([first, account("b", host: "ghe.example.com", login: "work", adapter: switchable)])
        await switchable.hold()

        let pass = Task { await model.refresh() }
        await switchable.waitUntilHeld()
        model.reconfigure(accounts: [
            first, account("b", host: "ghe.example.com", login: "other", adapter: switchable),
        ])
        await switchable.release()
        await pass.value

        #expect(rows(on: "ghe.example.com", of: model).isEmpty)
        #expect(model.states[second] == nil)
    }

    @Test("a host that differs only in case keeps the list")
    func hostCaseKeepsList() async {
        let first = account("a", adapter: MockAdapter(now: testNow))
        let enterpriseAdapter = MockAdapter(pullRequests: enterprise)
        let model = makeModel([first, account("b", host: "GHE.example.com", adapter: enterpriseAdapter)])
        await model.refresh()

        model.reconfigure(accounts: [first, account("b", host: "ghe.example.com", adapter: enterpriseAdapter)])

        #expect(rows(on: "ghe.example.com", of: model).count == 2)
        #expect(model.states[second] != nil)
    }
}
