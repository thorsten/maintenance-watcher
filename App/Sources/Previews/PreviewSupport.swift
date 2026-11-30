import Foundation
import MaintenanceCore
import SwiftUI

// Every preview is backed by the mock adapter. Nothing here touches the network or the disk.

enum PreviewData {
    static let pullRequests = MockData.pullRequests(now: Date())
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

/// Shows the popover for an adapter and refreshes once, as the app does at launch.
struct PreviewHost: View {
    @State private var model: PullRequestListModel

    init(adapter: MockAdapter, cached: Bool = false) {
        let cache: any ListCaching = cached ? PreviewCache() : NoListCache()
        _model = State(initialValue: PullRequestListModel(adapter: adapter, isMock: true, cache: cache))
    }

    var body: some View {
        PopoverView(model: model)
            .task { await model.refresh() }
    }
}
