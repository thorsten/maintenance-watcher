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
    package func block(until resetAt: Date) -> AdapterError {
        blockedUntil = resetAt
        return .rateLimited(resetAt: resetAt)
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
