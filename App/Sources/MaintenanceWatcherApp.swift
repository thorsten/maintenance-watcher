import AppKit
import SwiftUI

@main
struct MaintenanceWatcherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // The app lives in the menu bar; the delegate owns its only item. A scene is required all the same.
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private var scheduler: RefreshScheduler?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let options = LaunchOptions()
        // As a test host the app shows nothing, reads no token and touches neither network nor cache.
        guard !options.isRunningTests else { return }

        // Mock data must not replace the cached list of the real account.
        var cache: any ListCaching = NoListCache()
        if !options.useMock, let file = FileListCache.standard() {
            cache = file
        }
        let model = PullRequestListModel(
            adapter: options.makeAdapter(), isMock: options.useMock, cache: cache, links: SystemLinkOpener()
        )
        statusItem = StatusItemController(model: model)
        let scheduler = RefreshScheduler(model: model)
        scheduler.start()
        self.scheduler = scheduler
    }

    func applicationWillTerminate(_ notification: Notification) {
        scheduler?.stop()
    }
}
