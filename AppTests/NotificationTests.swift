import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@MainActor
@Suite("Notifications (F9)")
struct NotificationTests {
    private let list = MockData.pullRequests(now: testNow)
    private var quiet: [UpdatePullRequest] { list.filter { !$0.isSecurity && $0.origin != .agent } }

    private func makeModel(
        _ results: [Result<[UpdatePullRequest], AdapterError>],
        ledger: MemoryLedgerStore = MemoryLedgerStore(),
        notifier: RecordingNotifier,
        logger: RecordingLogger = RecordingLogger()
    ) -> PullRequestListModel {
        PullRequestListModel(
            adapter: ScriptedAdapter(results: results), isMock: true, ledgerStore: ledger, notifier: notifier,
            logger: logger, now: { testNow }
        )
    }

    @Test("the first refresh after installation notifies nothing")
    func firstRefresh() async {
        let notifier = RecordingNotifier()
        let model = makeModel([.success(list)], notifier: notifier)

        await model.refresh()

        #expect(notifier.posted.isEmpty)
    }

    @Test("a new security update and a new agent pull request notify once, with repository and package")
    func notifiesOnce() async {
        let notifier = RecordingNotifier()
        let model = makeModel([.success(quiet), .success(list), .success(list)], notifier: notifier)

        await model.refresh()
        await model.refresh()
        await model.refresh()

        #expect(notifier.posted.map(\.title) == ["Security update", "Prepared by the agent"])
        #expect(
            notifier.posted.map(\.body) == [
                "acme/storefront: guzzlehttp/guzzle 7.9.2 → 7.9.3",
                "acme/storefront: 3 packages",
            ])
        #expect(notifier.posted.first?.url.absoluteString == "https://github.com/acme/storefront/pull/412")
        #expect(Set(notifier.posted.map(\.identifier)).count == 2)
    }

    @Test("a restart does not repeat a notification: the ledger is stored")
    func acrossRestart() async {
        let ledger = MemoryLedgerStore()
        let notifier = RecordingNotifier()
        let before = makeModel([.success(quiet), .success(list)], ledger: ledger, notifier: notifier)
        await before.refresh()
        await before.refresh()
        #expect(notifier.posted.count == 2)

        let after = makeModel([.success(list)], ledger: ledger, notifier: notifier)
        await after.refresh()

        #expect(notifier.posted.count == 2)
    }

    @Test("a switched-off kind stays silent")
    func switchedOff() async {
        let notifier = RecordingNotifier()
        let model = makeModel([.success(quiet), .success(list)], notifier: notifier)
        model.enabledNotificationKinds = [.ciFailed, .agentPrepared]

        await model.refresh()
        await model.refresh()

        #expect(notifier.posted.map(\.title) == ["Prepared by the agent"])
    }

    @Test("a hidden pull request does not notify, a filtered one does")
    func hiddenAndFiltered() async {
        let notifier = RecordingNotifier()
        let model = makeModel([.success(quiet), .success(list)], notifier: notifier)
        model.ignoreList = IgnoreList(packages: ["guzzlehttp/guzzle"])
        model.filter = ListFilter(text: "nothing matches this")

        await model.refresh()
        await model.refresh()

        #expect(model.groups.isEmpty)
        #expect(notifier.posted.map(\.title) == ["Prepared by the agent"])
    }

    @Test("a failed refresh notifies nothing and keeps the ledger")
    func failedRefresh() async {
        let ledger = MemoryLedgerStore()
        let notifier = RecordingNotifier()
        let model = makeModel(
            [.success(quiet), .failure(.network), .success(list)], ledger: ledger, notifier: notifier)

        await model.refresh()
        let primed = ledger.load()
        await model.refresh()

        #expect(ledger.load() == primed)
        #expect(notifier.posted.isEmpty)

        await model.refresh()
        #expect(notifier.posted.count == 2)
    }

    @Test("a pull request that links elsewhere is never put into a notification")
    func foreignLink() async throws {
        let hostile = try #require(list.first { $0.isSecurity }).with(
            webURL: try #require(URL(string: "https://evil.example.com/x"))
        )
        let notifier = RecordingNotifier()
        let model = makeModel([.success(quiet), .success(quiet + [hostile])], notifier: notifier)

        await model.refresh()
        await model.refresh()

        #expect(notifier.posted.isEmpty)
    }

    @Test("a click on a notification opens only links the policy allows")
    func openFromNotification() throws {
        let links = RecordingLinks()
        let model = PullRequestListModel(adapter: MockAdapter.empty, links: links)

        model.open(try #require(URL(string: "https://github.com/acme/storefront/pull/412")))
        model.open(try #require(URL(string: "https://evil.example.com/acme/storefront/pull/412")))
        model.open(try #require(URL(string: "file:///etc/passwd")))

        #expect(links.opened.map(\.absoluteString) == ["https://github.com/acme/storefront/pull/412"])
    }

    @Test("the notification text follows the language")
    func language() async {
        let notifier = RecordingNotifier()
        let model = makeModel([.success(quiet), .success(list)], notifier: notifier)
        model.strings = Strings(language: .de)

        await model.refresh()
        await model.refresh()

        #expect(notifier.posted.map(\.title) == ["Security-Update", "Vom Agent vorbereitet"])
        #expect(notifier.posted.last?.body == "acme/storefront: 3 Pakete")
    }

    @Test("refreshes are logged with numbers only")
    func logging() async {
        let logger = RecordingLogger()
        let model = makeModel(
            [.success(quiet), .success(list), .failure(.auth)], notifier: RecordingNotifier(), logger: logger)

        await model.refresh()
        await model.refresh()
        await model.refresh()

        #expect(
            logger.events == [
                .refreshStarted, .refreshFinished(updates: 8, counter: 6, seconds: 0),
                .refreshStarted, .refreshFinished(updates: 10, counter: 8, seconds: 0), .notificationsPosted(2),
                .refreshStarted, .refreshFailed(account: 1, .auth),
            ])
    }

    @Test("the ledger file survives a restart and holds no titles")
    func ledgerFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("maintenance-watcher-ledger-\(UUID().uuidString)/notifications.json")
        let store = FileLedgerStore(fileURL: url)
        #expect(store.load() == NotificationLedger())

        let ledger = ChangeDetector.detect(current: list, ledger: NotificationLedger()).ledger
        store.save(ledger)

        #expect(FileLedgerStore(fileURL: url).load() == ledger)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("\"schema_version\":1"))
        #expect(!text.contains("guzzle"))
        #expect(!text.contains("Bump"))

        try "not json".write(to: url, atomically: true, encoding: .utf8)
        #expect(store.load() == NotificationLedger())
    }
}
