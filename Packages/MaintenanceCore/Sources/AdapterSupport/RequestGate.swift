import Foundation
import MaintenanceCore

/// Bounds how many requests of one client are in flight, and remembers a rate limit block.
///
/// Every part of a refresh sends through one client, so the bound holds for all of them together. After a
/// rate-limit answer no request is sent before the time the block lasts until. The gate sends nothing itself.
package actor RequestGate {
    /// The wait when an answer says it is rate limited but not for how long.
    package static let defaultBackoff: TimeInterval = 60
    /// No header may block an account for longer than this.
    package static let longestBackoff: TimeInterval = 3600

    private let maxConcurrentRequests: Int
    private let now: @Sendable () -> Date
    private var blockedUntil: Date?
    private var inFlight = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// A limit below 1 counts as 1.
    package init(maxConcurrentRequests: Int, now: @escaping @Sendable () -> Date) {
        self.maxConcurrentRequests = max(maxConcurrentRequests, 1)
        self.now = now
    }

    /// How many pieces of work wait for a slot.
    package var queuedCount: Int { waiting.count }

    /// Throws `AdapterError.rateLimited(resetAt:)` while a block lies in the future.
    package func checkOpen() throws {
        if let blockedUntil, blockedUntil > now() {
            throw AdapterError.rateLimited(resetAt: blockedUntil)
        }
    }

    /// Waits for a slot, checks the block again, runs `work`, and frees the slot on every path.
    ///
    /// `work` runs off the gate, so a request in flight does not hold the gate's executor. That holds while the
    /// package does not enable `NonisolatedNonsendingByDefault`; if it ever does, re-read this method.
    package func withSlot<Output: Sendable>(
        _ work: @Sendable () async throws -> Output
    ) async throws -> Output {
        await acquireSlot()
        defer { releaseSlot() }
        // The wait may have been long enough for another request to be told to back off.
        try checkOpen()
        return try await work()
    }

    /// Remembers the block and returns the error to throw.
    ///
    /// The time comes from a header, so it is bounded here, for every client at once: no block lasts longer
    /// than `longestBackoff`, and a time that is not finite or not ahead counts as absent and gives
    /// `defaultBackoff`. A header must neither block the account for good nor hand on a time nothing can wait for.
    package func block(until resetAt: Date) -> AdapterError {
        let current = now()
        let seconds = resetAt.timeIntervalSince(current)
        let bounded: Date
        if seconds.isFinite, seconds > 0 {
            bounded = current.addingTimeInterval(min(seconds, RequestGate.longestBackoff))
        } else {
            bounded = current.addingTimeInterval(RequestGate.defaultBackoff)
        }
        blockedUntil = bounded
        return .rateLimited(resetAt: bounded)
    }

    private func acquireSlot() async {
        guard inFlight >= maxConcurrentRequests else {
            inFlight += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Hands the slot to the request that waited longest, or frees it.
    private func releaseSlot() {
        if waiting.isEmpty {
            inFlight -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }
}
