import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

extension AccountListModelTests {
    @Test("a refresh asked for during a pass runs once more, however often it was asked")
    func refreshAskedDuringAPassRunsOnceMore() async {
        let switchable = SwitchableAdapter(mockList)
        let model = makeModel([account("a", adapter: switchable)])
        await switchable.hold()

        let first = Task { await model.refresh() }
        await switchable.waitUntilHeld()
        let more = (0..<3).map { _ in Task { await model.refresh() } }
        await Task.yield()
        await switchable.release()
        await first.value
        for task in more { await task.value }

        #expect(await switchable.calls == 2)
        #expect(!model.isRefreshing)
    }

    @Test("the pass that follows asks the accounts as they are then")
    func followUpPassAsksTheNewAccounts() async {
        let switchable = SwitchableAdapter(mockList)
        let first = account("a", adapter: switchable)
        let model = makeModel([first])
        await switchable.hold()

        let pass = Task { await model.refresh() }
        await switchable.waitUntilHeld()
        model.reconfigure(accounts: [
            first, account("b", host: "ghe.example.com", adapter: MockAdapter(pullRequests: enterprise)),
        ])
        let asked = Task { await model.refresh() }
        await Task.yield()
        await switchable.release()
        await pass.value
        await asked.value

        #expect(model.states[second] != nil)
        #expect(model.states[second]?.error == nil)
        #expect(rows(on: "ghe.example.com", of: model).count == enterprise.count)
    }

    @Test("a caller that is cancelled does not fail the accounts")
    func cancelledCallerDoesNotFailTheAccounts() async {
        let switchable = SwitchableAdapter(mockList)
        let model = makeModel([account("a", adapter: switchable)])
        await switchable.hold()

        let caller = Task { await model.refresh() }
        await switchable.waitUntilHeld()
        caller.cancel()
        await switchable.release()
        await caller.value

        #expect(model.failures.isEmpty)
        #expect(model.totalCount == mockList.count)
        #expect(!model.isRefreshing)
    }
}
