import AppKit

/// Refreshes on a schedule and when the Mac wakes from sleep (F8). The model decides how long to wait.
@MainActor
final class RefreshScheduler {
    private let model: PullRequestListModel
    private var loop: Task<Void, Never>?
    private var wakeObserver: (any NSObjectProtocol)?

    init(model: PullRequestListModel) {
        self.model = model
    }

    /// Refreshes now, then again after every delay the model asks for.
    func start() {
        restart()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.model.refreshesOnWake else { return }
                self.restart()
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = nil
    }

    private func restart() {
        loop?.cancel()
        loop = Task { [model] in
            while !Task.isCancelled {
                await model.refresh()
                do {
                    try await Task.sleep(for: .seconds(model.nextRefreshDelay))
                } catch {
                    return
                }
            }
        }
    }
}
