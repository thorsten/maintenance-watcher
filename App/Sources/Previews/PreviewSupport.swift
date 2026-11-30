import Foundation
import MaintenanceCore
import SwiftUI

// Every preview is backed by the mock adapter. Nothing here touches the network.

enum PreviewData {
    static let pullRequests = MockData.pullRequests(now: Date())
}

/// Shows the popover for an adapter and loads its list once, as the app does at launch.
struct PreviewHost: View {
    @State private var model: PullRequestListModel

    init(adapter: MockAdapter) {
        _model = State(initialValue: PullRequestListModel(adapter: adapter, isMock: true))
    }

    var body: some View {
        PopoverView(model: model)
            .task { await model.refresh() }
    }
}
