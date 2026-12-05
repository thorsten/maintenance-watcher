import Foundation
import MaintenanceCore
import Testing

@testable import AdapterSupport

@Suite("RequestGate", .timeLimit(.minutes(1)))
struct RequestGateTests {
    /// A clock the test moves by hand.
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var current = Date(timeIntervalSince1970: 1_000_000)

        var now: Date { lock.withLock { current } }
        func advance(by seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
    }

    /// Work waits here until the test opens it.
    private actor Latch {
        private var isOpen = false
        private var waiters: [CheckedContinuation<Void, Never>] = []

        func wait() async {
            if isOpen { return }
            await withCheckedContinuation { waiters.append($0) }
        }

        func open() {
            isOpen = true
            for waiter in waiters { waiter.resume() }
            waiters = []
        }
    }

    /// Records which work started, in which order, and how many ran at once.
    private actor Recorder {
        private(set) var started: [Int] = []
        private(set) var peak = 0
        private var running = 0

        func start(_ index: Int) {
            started.append(index)
            running += 1
            peak = max(peak, running)
        }

        func finish() { running -= 1 }
    }

    private struct Failure: Error, Equatable {}

    private func makeGate(limit: Int, clock: Clock = Clock()) -> RequestGate {
        RequestGate(maxConcurrentRequests: limit, now: { clock.now })
    }

    /// Lets the other tasks run until `condition` holds.
    private func eventually(_ condition: () async -> Bool) async {
        while await !condition() { await Task.yield() }
    }

    @Test("never more than the limit run at once, and they start in the order they asked")
    func limitsAndOrders() async throws {
        let gate = makeGate(limit: 2)
        let recorder = Recorder()
        let latches = (0..<5).map { _ in Latch() }
        var tasks: [Task<Void, Error>] = []
        for index in 0..<5 {
            tasks.append(
                Task {
                    try await gate.withSlot {
                        await recorder.start(index)
                        await latches[index].wait()
                        await recorder.finish()
                    }
                })
            if index < 2 {
                await eventually { await recorder.started.count == index + 1 }
            } else {
                await eventually { await gate.queuedCount == index - 1 }
            }
        }
        #expect(await recorder.started == [0, 1])
        for index in 0..<5 {
            await latches[index].open()
            try await tasks[index].value
        }
        #expect(await recorder.started == [0, 1, 2, 3, 4])
        #expect(await recorder.peak == 2)
    }

    @Test("work that throws frees its slot for the next waiter")
    func throwingWorkFreesSlot() async throws {
        let gate = makeGate(limit: 1)
        let first = Latch()
        let recorder = Recorder()
        let holder = Task {
            try await gate.withSlot { () -> Int in
                await recorder.start(0)
                await first.wait()
                throw Failure()
            }
        }
        await eventually { await recorder.started.count == 1 }
        let waiter = Task {
            try await gate.withSlot { () -> Int in
                await recorder.start(1)
                return 7
            }
        }
        await eventually { await gate.queuedCount == 1 }
        await first.open()
        await #expect(throws: Failure.self) { try await holder.value }
        #expect(try await waiter.value == 7)
        #expect(try await gate.withSlot { 8 } == 8)
    }

    @Test("a block is returned, refuses checkOpen until the clock passes it, then lifts")
    func blockExpires() async throws {
        let clock = Clock()
        let gate = makeGate(limit: 1, clock: clock)
        try await gate.checkOpen()
        let resetAt = clock.now.addingTimeInterval(60)
        let error = await gate.block(until: resetAt)
        #expect(error == .rateLimited(resetAt: resetAt))
        await #expect(throws: AdapterError.rateLimited(resetAt: resetAt)) { try await gate.checkOpen() }
        clock.advance(by: 59)
        await #expect(throws: AdapterError.rateLimited(resetAt: resetAt)) { try await gate.checkOpen() }
        clock.advance(by: 1)
        try await gate.checkOpen()
    }

    @Test("a block set while work waits stops that work without running it, and the slot is free afterwards")
    func blockWhileWaiting() async throws {
        let clock = Clock()
        let gate = makeGate(limit: 1, clock: clock)
        let held = Latch()
        let recorder = Recorder()
        let holder = Task {
            try await gate.withSlot {
                await recorder.start(0)
                await held.wait()
            }
        }
        await eventually { await recorder.started.count == 1 }
        let waiter = Task {
            try await gate.withSlot { await recorder.start(1) }
        }
        await eventually { await gate.queuedCount == 1 }
        let resetAt = clock.now.addingTimeInterval(60)
        _ = await gate.block(until: resetAt)
        await held.open()
        try await holder.value
        await #expect(throws: AdapterError.rateLimited(resetAt: resetAt)) { try await waiter.value }
        #expect(await recorder.started == [0])
        clock.advance(by: 60)
        #expect(try await gate.withSlot { 3 } == 3)
    }

    @Test("a limit of 0 behaves like 1")
    func zeroLimitIsOne() async throws {
        let gate = makeGate(limit: 0)
        let held = Latch()
        let recorder = Recorder()
        let first = Task {
            try await gate.withSlot {
                await recorder.start(0)
                await held.wait()
            }
        }
        await eventually { await recorder.started.count == 1 }
        let second = Task { try await gate.withSlot { await recorder.start(1) } }
        await eventually { await gate.queuedCount == 1 }
        #expect(await recorder.started == [0])
        await held.open()
        try await first.value
        try await second.value
        #expect(await recorder.started == [0, 1])
    }

    @Test("a task cancelled while it waits still gets its slot later and frees it")
    func cancelledWaiterDoesNotLeakSlot() async throws {
        let gate = makeGate(limit: 1)
        let held = Latch()
        let recorder = Recorder()
        let holder = Task {
            try await gate.withSlot {
                await recorder.start(0)
                await held.wait()
            }
        }
        await eventually { await recorder.started.count == 1 }
        let waiter = Task {
            try await gate.withSlot { await recorder.start(1) }
        }
        await eventually { await gate.queuedCount == 1 }
        waiter.cancel()
        // Cancelling does not remove it from the queue: it still waits for its turn.
        #expect(await gate.queuedCount == 1)
        #expect(await recorder.started == [0])
        await held.open()
        try await holder.value
        try await waiter.value
        #expect(await recorder.started == [0, 1])
        #expect(await gate.queuedCount == 0)
        #expect(try await gate.withSlot { 5 } == 5)
    }

    @Test("the default backoff is a minute and the longest an hour")
    func constants() {
        #expect(RequestGate.defaultBackoff == 60)
        #expect(RequestGate.longestBackoff == 3600)
    }

    @Test("a block never lasts longer than an hour, whatever time was asked for")
    func blockIsCapped() async {
        let clock = Clock()
        let gate = makeGate(limit: 1, clock: clock)

        let error = await gate.block(until: clock.now.addingTimeInterval(1e30))

        #expect(error == .rateLimited(resetAt: clock.now.addingTimeInterval(RequestGate.longestBackoff)))
    }

    @Test(
        "a block until a time that is not finite or not ahead lasts a minute",
        arguments: [Double.infinity, -Double.infinity, Double.nan, -5, 0])
    func blockWithoutUsableTime(_ offset: TimeInterval) async {
        let clock = Clock()
        let gate = makeGate(limit: 1, clock: clock)

        let error = await gate.block(until: clock.now.addingTimeInterval(offset))

        #expect(error == .rateLimited(resetAt: clock.now.addingTimeInterval(RequestGate.defaultBackoff)))
        await #expect(throws: AdapterError.self) { try await gate.checkOpen() }
    }
}
