import SwiftUI

@main
struct MaintenanceWatcherApp: App {
    @State private var model: PullRequestListModel

    init() {
        let options = LaunchOptions()
        let model = PullRequestListModel(adapter: options.makeAdapter(), isMock: options.useMock)
        _model = State(initialValue: model)
        // The counter must be there before the popover is opened for the first time.
        if options.refreshesAtLaunch {
            Task { await model.refresh() }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverView(model: model)
        } label: {
            MenuBarLabel(counter: model.counter)
        }
        .menuBarExtraStyle(.window)
    }
}
