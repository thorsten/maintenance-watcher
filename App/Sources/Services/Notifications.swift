import Foundation
import MaintenanceCore
import UserNotifications

/// Remembers which events were notified, so a restart does not repeat them (F9).
protocol LedgerStoring: Sendable {
    func load() -> NotificationLedger
    func save(_ ledger: NotificationLedger)
}

struct NoLedgerStore: LedgerStoring {
    func load() -> NotificationLedger { NotificationLedger() }
    func save(_ ledger: NotificationLedger) {}
}

/// The ledger as `notifications.json` in the app's Application Support directory. It holds pull request
/// identities and states only.
struct FileLedgerStore: LedgerStoring {
    let fileURL: URL

    static func standard(bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "info.rinne.maintenance-watcher")
        -> FileLedgerStore?
    {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let directory = support.appendingPathComponent(bundleIdentifier, isDirectory: true)
        return FileLedgerStore(fileURL: directory.appendingPathComponent("notifications.json"))
    }

    private struct Document: Codable {
        var schemaVersion: Int
        var ledger: NotificationLedger

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
            case ledger
        }
    }

    private static let currentSchemaVersion = 1

    /// A missing, corrupt or foreign file gives a fresh ledger: the next refresh then notifies nothing,
    /// which is the safe side.
    func load() -> NotificationLedger {
        guard let data = try? Data(contentsOf: fileURL),
            let document = try? JSONDecoder().decode(Document.self, from: data),
            document.schemaVersion == FileLedgerStore.currentSchemaVersion
        else { return NotificationLedger() }
        return document.ledger
    }

    func save(_ ledger: NotificationLedger) {
        let document = Document(schemaVersion: FileLedgerStore.currentSchemaVersion, ledger: ledger)
        guard let data = try? JSONEncoder().encode(document) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? data.write(to: fileURL, options: .atomic)
    }
}

/// What a notification says. Repository and package names are untrusted input and are used as plain text.
struct NotificationContent: Equatable {
    var identifier: String
    var title: String
    var body: String
    var url: URL

    init(_ event: NotificationEvent, strings: Strings) {
        let pullRequest = event.pullRequest
        identifier = "\(event.kind.rawValue):\(pullRequest.id.description)"
        switch event.kind {
        case .securityUpdate: title = strings(.notifyTitleSecurity)
        case .ciFailed: title = strings(.notifyTitleCiFailed)
        case .agentPrepared: title = strings(.notifyTitleAgent)
        }
        body = "\(pullRequest.repository.fullName): \(pullRequest.summary(strings))"
        url = pullRequest.webURL
    }
}

@MainActor
protocol NotificationPosting {
    func post(_ notifications: [NotificationContent]) async
}

struct NoNotifier: NotificationPosting {
    func post(_ notifications: [NotificationContent]) async {}
}

/// System notifications. A click opens the pull request through `open`, which applies the link policy.
@MainActor
final class SystemNotifier: NSObject, NotificationPosting, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private let open: @MainActor (URL) -> Void
    private var askedForPermission = false

    init(open: @escaping @MainActor (URL) -> Void) {
        self.open = open
        super.init()
        center.delegate = self
    }

    func post(_ notifications: [NotificationContent]) async {
        guard !notifications.isEmpty, await isAllowed() else { return }
        for notification in notifications {
            let content = UNMutableNotificationContent()
            content.title = notification.title
            content.body = notification.body
            content.userInfo = [SystemNotifier.urlKey: notification.url.absoluteString]
            let request = UNNotificationRequest(identifier: notification.identifier, content: content, trigger: nil)
            try? await center.add(request)
        }
    }

    /// Asks once, when the first notification is due, not at launch.
    private func isAllowed() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional: return true
        case .notDetermined:
            guard !askedForPermission else { return false }
            askedForPermission = true
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        default: return false
        }
    }

    private nonisolated static let urlKey = "url"

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let address = response.notification.request.content.userInfo[SystemNotifier.urlKey] as? String
        guard let address, let url = URL(string: address) else { return }
        await MainActor.run { open(url) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
