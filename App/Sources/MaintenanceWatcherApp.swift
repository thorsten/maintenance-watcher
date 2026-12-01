import AppKit
import MaintenanceCore
import SwiftUI

@main
struct MaintenanceWatcherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // The app lives in the menu bar; the delegate owns its only item and the settings window. A scene is
        // required all the same; its own Settings command is replaced, so that Command-comma opens the window.
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button {
                    delegate.openSettings()
                } label: {
                    Text(verbatim: delegate.settingsCommandTitle)
                }
                .keyboardShortcut(",")
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: AppController?
    private var statusItem: StatusItemController?
    private var settingsWindow: SettingsWindowController?
    private var scheduler: RefreshScheduler?
    private var notifier: SystemNotifier?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let options = LaunchOptions()
        // As a test host the app shows nothing, reads no token and touches neither network nor disk.
        guard !options.isRunningTests else { return }

        let controller = options.useMock ? AppDelegate.mockController() : liveController()
        self.controller = controller
        let settingsWindow = SettingsWindowController(controller: controller)
        self.settingsWindow = settingsWindow
        controller.openSettings = { [weak settingsWindow] in settingsWindow?.show() }
        statusItem = StatusItemController(controller: controller)
        let scheduler = RefreshScheduler(model: controller.model)
        scheduler.start()
        self.scheduler = scheduler
    }

    /// Quitting with unsaved settings asks like closing the window does. Sparkle quits through here as well.
    /// The answer is decided here: `.terminateCancel` for a refusal, `.terminateLater` only when the question's
    /// answer will come, and `reply(toApplicationShouldTerminate:)` is called from that answer alone.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let controller, let settingsWindow, controller.settingsCloseBehaviour == .ask else {
            return .terminateNow
        }
        let plan = settingsWindow.planQuit()
        let answer = SettingsWindowController.terminateAnswer(for: plan)
        if answer == .terminateLater {
            settingsWindow.carryOutQuit(plan) { mayQuit in
                NSApp.reply(toApplicationShouldTerminate: mayQuit)
            }
        }
        return answer
    }

    func applicationWillTerminate(_ notification: Notification) {
        scheduler?.stop()
        // Nothing unsaved is left here: `applicationShouldTerminate` asked.
        controller?.discardSettings()
    }

    func openSettings() {
        controller?.openSettings()
    }

    /// The name of the Settings command; the app's menu is not shown, but its shortcut works.
    var settingsCommandTitle: String {
        (controller?.strings ?? Strings(language: .system))(.actionSettings)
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
            makeAdapter: { account, settings, resolver in
                AdapterFactory.adapter(for: account, settings: settings, resolver: resolver, session: session)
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
        let controller = AppController(dependencies: dependencies) { accounts, _ in
            PullRequestListModel(
                accounts: accounts,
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
            makeAdapter: { _, _, _ in MockAdapter() }
        )
        return AppController(dependencies: dependencies) { accounts, _ in
            PullRequestListModel(accounts: accounts, isMock: true, links: SystemLinkOpener())
        }
    }
}
