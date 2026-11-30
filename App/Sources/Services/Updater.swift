import Foundation
import Sparkle

/// Signed auto-update from GitHub Releases (F13).
@MainActor
protocol UpdateChecking: AnyObject {
    /// False when this build has no update feed or no public key: the updater is switched off then.
    var isAvailable: Bool { get }
    var canCheckForUpdates: Bool { get }
    /// The check on start and on a schedule. The owner can switch it off.
    var checksAutomatically: Bool { get set }
    /// The manual "Check for Updates…".
    func checkForUpdates()
}

/// No updater: mock mode, tests, previews, and builds without a public key.
@MainActor
final class NoUpdater: UpdateChecking {
    let isAvailable = false
    let canCheckForUpdates = false
    var checksAutomatically = false
    func checkForUpdates() {}
}

/// Sparkle 2. It verifies the EdDSA signature of every update before installing it.
@MainActor
final class SparkleUpdater: UpdateChecking {
    private let controller: SPUStandardUpdaterController

    /// Returns `nil` unless the bundle carries a feed address and a public key. Without the key Sparkle
    /// could not verify anything, so nothing is offered.
    init?(bundle: Bundle = .main) {
        guard SparkleUpdater.isConfigured(bundle.infoDictionary ?? [:]) else { return nil }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    /// An `https` feed and a public key that looks like one (32 bytes, base64).
    nonisolated static func isConfigured(_ info: [String: Any]) -> Bool {
        guard let feed = info["SUFeedURL"] as? String, let url = URL(string: feed), url.scheme == "https",
            url.host?.isEmpty == false,
            let key = info["SUPublicEDKey"] as? String, let data = Data(base64Encoded: key), data.count == 32
        else { return false }
        return true
    }

    let isAvailable = true
    var canCheckForUpdates: Bool { controller.updater.canCheckForUpdates }

    /// Sparkle keeps this in the user defaults itself; it is not duplicated in `settings.json`.
    var checksAutomatically: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}
