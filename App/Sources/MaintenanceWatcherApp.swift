import AppKit
import GitHubAdapter
import MaintenanceCore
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
    private var notifier: SystemNotifier?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let options = LaunchOptions()
        // As a test host the app shows nothing, reads no token and touches neither network nor disk.
        guard !options.isRunningTests else { return }

        let controller = options.useMock ? AppDelegate.mockController() : liveController()
        statusItem = StatusItemController(controller: controller)
        let scheduler = RefreshScheduler(model: controller.model)
        scheduler.start()
        self.scheduler = scheduler
    }

    func applicationWillTerminate(_ notification: Notification) {
        scheduler?.stop()
    }

    /// The real thing: settings file, keychain, cache, ledger, log file, system notifications.
    private func liveController() -> AppController {
        let logger = FileLogger.standardURL().map { FileLogger(fileURL: $0) }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        logger?.log(.started(version: version, mock: false))

        weak var openingModel: PullRequestListModel?
        let notifier = SystemNotifier { url in openingModel?.open(url) }
        self.notifier = notifier

        // No HTTP cache and no cookies on disk: the only list the app keeps is its own cache file, which
        // holds pull request metadata and no bodies.
        let session = URLSession(configuration: .ephemeral)

        let dependencies = AppController.Dependencies(
            settingsStore: SettingsStore.standard(),
            tokenStore: KeychainTokenStore(),
            loginItem: SystemLoginItem(),
            logger: logger ?? NoLogger(),
            makeAdapter: { settings, resolver in
                let host = settings.primaryAccount.host
                return GitHubAdapter(
                    host: host, tokenProvider: { try await resolver.token(host: host) },
                    rules: settings.classificationRules, session: session
                )
            },
            applyTheme: { theme in
                switch theme {
                case .system: NSApp.appearance = nil
                case .light: NSApp.appearance = NSAppearance(named: .aqua)
                case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
                }
            },
            setLogLevel: { level in logger?.level = level },
            copyText: { text in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            },
            // Nil, and therefore off, while the build carries no public key.
            updater: SparkleUpdater() ?? NoUpdater()
        )
        let controller = AppController(dependencies: dependencies) { adapter, settings in
            PullRequestListModel(
                adapter: adapter,
                host: settings.primaryAccount.host,
                scope: settings.primaryAccount.adapterScope,
                cache: FileListCache.standard() ?? NoListCache(),
                links: SystemLinkOpener(),
                ledgerStore: FileLedgerStore.standard() ?? NoLedgerStore(),
                notifier: notifier,
                logger: logger ?? NoLogger()
            )
        }
        openingModel = controller.model
        return controller
    }

    /// Mock mode: the sample list, with nothing read from or written to the real account's files.
    private static func mockController() -> AppController {
        let dependencies = AppController.Dependencies(
            settingsStore: nil,
            tokenStore: NoTokenStore(),
            loginItem: MemoryLoginItem(),
            logger: NoLogger(),
            makeAdapter: { _, _ in MockAdapter() }
        )
        return AppController(dependencies: dependencies) { adapter, _ in
            PullRequestListModel(adapter: adapter, isMock: true, links: SystemLinkOpener())
        }
    }
}
