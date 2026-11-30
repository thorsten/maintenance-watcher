import ServiceManagement

/// Launch at login (F12). The system keeps the truth; the setting only mirrors it.
@MainActor
protocol LoginItemControlling {
    var isEnabled: Bool { get }
    /// Returns false when the system refused the change.
    func setEnabled(_ enabled: Bool) -> Bool
}

struct SystemLoginItem: LoginItemControlling {
    var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            return false
        }
    }
}

/// Remembers the switch without touching the system: previews, tests and mock mode.
@MainActor
final class MemoryLoginItem: LoginItemControlling {
    private(set) var isEnabled: Bool
    var refuses = false

    init(isEnabled: Bool = false) {
        self.isEnabled = isEnabled
    }

    func setEnabled(_ enabled: Bool) -> Bool {
        guard !refuses else { return false }
        isEnabled = enabled
        return true
    }
}
