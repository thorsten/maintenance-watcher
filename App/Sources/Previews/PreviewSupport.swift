import Foundation
import MaintenanceCore
import SwiftUI

// Every preview is backed by the mock adapter. Nothing here touches the network, the disk, the keychain
// or the login items.

enum PreviewData {
    static let pullRequests = MockData.pullRequests(now: Date())
    /// The states of the agent's status comment that the standard list does not have.
    static let agentStates = MockData.agentStates(now: Date())
}

/// A cache that already holds the mock list, twenty minutes old: what the app shows after a restart.
struct PreviewCache: ListCaching {
    func load() -> CachedList? {
        CachedList(
            schemaVersion: CachedList.currentSchemaVersion,
            savedAt: Date().addingTimeInterval(-20 * 60),
            pullRequests: PreviewData.pullRequests
        )
    }

    func save(_ pullRequests: [UpdatePullRequest], at date: Date) {}
}

/// A token store that forgets: nothing is ever kept.
struct NoTokenStore: TokenStoring {
    func token(for key: TokenKey) -> String? { nil }
    func hasToken(for key: TokenKey) -> Bool { false }
    func save(_ token: String, for key: TokenKey) -> Bool { false }
    func delete(account: AccountID) -> Bool { true }
}

extension AppController {
    /// A controller that lives in memory only, around one adapter.
    static func inMemory(
        adapter: any PlatformAdapter,
        settings: AppSettings = AppSettings(),
        cache: any ListCaching = NoListCache()
    ) -> AppController {
        let dependencies = Dependencies(
            settingsStore: nil,
            tokenStore: NoTokenStore(),
            loginItem: MemoryLoginItem(),
            logger: NoLogger(),
            makeAdapter: { _, _ in adapter }
        )
        let controller = AppController(dependencies: dependencies) { adapter, _ in
            PullRequestListModel(adapter: adapter, isMock: true, cache: cache)
        }
        controller.apply(settings)
        return controller
    }
}

/// Shows the popover for an adapter and refreshes once, as the app does at launch.
struct PreviewHost: View {
    @State private var controller: AppController
    private let expandsAgentRows: Bool

    init(
        adapter: MockAdapter,
        cached: Bool = false,
        language: AppSettings.Language = .en,
        filter: ListFilter = .none,
        screen: AppController.Screen = .list,
        expandsAgentRows: Bool = false
    ) {
        self.expandsAgentRows = expandsAgentRows
        var settings = AppSettings()
        settings.general.language = language
        settings.filters = filter
        let cache: any ListCaching = cached ? PreviewCache() : NoListCache()
        let controller = AppController.inMemory(adapter: adapter, settings: settings, cache: cache)
        controller.screen = screen
        controller.showsFilter = !filter.isEmpty
        _controller = State(initialValue: controller)
    }

    var body: some View {
        PopoverView(controller: controller)
            .task {
                await controller.model.refresh()
                guard expandsAgentRows else { return }
                for row in controller.model.visibleRows where row.origin == .agent {
                    controller.model.toggleExpanded(row)
                }
            }
    }
}
