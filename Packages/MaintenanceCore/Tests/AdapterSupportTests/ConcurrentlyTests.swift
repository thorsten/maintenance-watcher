import Foundation
import Testing

@testable import AdapterSupport

@Suite("concurrently", .timeLimit(.minutes(1)))
struct ConcurrentlyTests {
    private struct Failure: Error, Equatable { var input: Int }

    /// Counts how many pieces of work run at once and the most that ever did.
    private actor Gauge {
        private(set) var running = 0
        private(set) var peak = 0

        func enter() {
            running += 1
            peak = max(peak, running)
        }

        func leave() { running -= 1 }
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

    @Test("results come in the order of the inputs when later inputs finish first")
    func keepsInputOrder() async throws {
        let results = try await concurrently([0, 1, 2, 3, 4], limit: 5) { input in
            try await Task.sleep(for: .milliseconds((5 - input) * 20))
            return input * 10
        }

        #expect(results == [0, 10, 20, 30, 40])
    }

    @Test("with a limit of two and six inputs, never more than two run at once")
    func respectsLimit() async throws {
        let gauge = Gauge()
        let latch = Latch()
        let call = Task {
            try await concurrently(Array(0..<6), limit: 2) { input in
                await gauge.enter()
                await latch.wait()
                await gauge.leave()
                return input
            }
        }

        // Two pieces of work are running, held by the latch: the limit is reached, not just allowed.
        while await gauge.running < 2 { await Task.yield() }
        // Give a third piece every chance to start. It must not while the first two are held.
        for _ in 0..<200 { await Task.yield() }
        #expect(await gauge.running == 2)
        #expect(await gauge.peak == 2)

        await latch.open()
        let results = try await call.value

        #expect(results == Array(0..<6))
        #expect(await gauge.peak == 2)
    }

    @Test("the first error ends the call and is the error thrown")
    func firstErrorEndsTheCall() async {
        do {
            _ = try await concurrently(Array(0..<6), limit: 2) { input -> Int in
                if input == 3 { throw Failure(input: input) }
                return input
            }
            Issue.record("expected an error")
        } catch {
            #expect(error as? Failure == Failure(input: 3))
        }
    }

    @Test("an empty input gives an empty result")
    func emptyInput() async throws {
        let results = try await concurrently([Int](), limit: 3) { $0 }

        #expect(results.isEmpty)
    }

    @Test("a limit of zero or less behaves like a limit of one", arguments: [0, -1])
    func limitBelowOne(_ limit: Int) async throws {
        let gauge = Gauge()

        let results = try await concurrently(Array(0..<4), limit: limit) { input in
            await gauge.enter()
            try await Task.sleep(for: .milliseconds(10))
            await gauge.leave()
            return input
        }

        #expect(results == Array(0..<4))
        #expect(await gauge.peak == 1)
    }
}
