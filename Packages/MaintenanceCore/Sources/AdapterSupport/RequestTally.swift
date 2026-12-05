import Foundation

/// Counts the requests of one refresh.
///
/// A client counts every request it sends on the tally of the task it runs in. Two refreshes of one adapter
/// at the same time, the scheduled one and the one Diagnostics runs, each have a tally of their own, so
/// neither counts the other's requests. The tally sends nothing.
package final class RequestTally: @unchecked Sendable {
    @TaskLocal private static var current: RequestTally?

    private let lock = NSLock()
    private var value = 0

    private func add() {
        lock.lock()
        defer { lock.unlock() }
        value += 1
    }

    private var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    /// Counts one request for the refresh this task belongs to. Outside of `counting` it does nothing.
    package static func note() {
        current?.add()
    }

    /// Runs `body` and returns its result with the number of requests noted inside it, child tasks included.
    package static func counting<Result: Sendable>(
        _ body: @Sendable () async throws -> Result
    ) async rethrows -> (result: Result, requests: Int) {
        let tally = RequestTally()
        let result = try await $current.withValue(tally) { try await body() }
        return (result, tally.count)
    }
}
