import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("Token memo")
struct TokenMemoTests {
    /// Counts the lookups and answers what the test set.
    private actor Source {
        private(set) var lookups = 0
        var answer: Result<String, AdapterError> = .success("placeholder-1")

        func set(_ answer: Result<String, AdapterError>) { self.answer = answer }

        func token() throws -> String {
            lookups += 1
            return try answer.get()
        }
    }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var current = Date(timeIntervalSince1970: 1_000_000)

        var now: Date { lock.withLock { current } }
        func advance(by seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
    }

    private func makeMemo(_ source: Source, clock: Clock = Clock()) -> TokenMemo {
        TokenMemo(lifetime: 30, now: { clock.now }, lookup: { (try await source.token(), true) })
    }

    @Test("the requests of one refresh share one lookup")
    func oneLookupPerRefresh() async throws {
        let source = Source()
        let memo = makeMemo(source)

        for _ in 0..<5 {
            #expect(try await memo.token() == "placeholder-1")
        }

        #expect(await source.lookups == 1)
    }

    @Test("requests at the same time share one lookup")
    func concurrentRequestsShareLookup() async throws {
        let source = Source()
        let memo = makeMemo(source)

        try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<8 { group.addTask { try await memo.token() } }
            for try await token in group { #expect(token == "placeholder-1") }
        }

        #expect(await source.lookups == 1)
    }

    @Test("after its lifetime the token is looked up again, so the next refresh sees a new one")
    func expires() async throws {
        let source = Source()
        let clock = Clock()
        let memo = makeMemo(source, clock: clock)

        #expect(try await memo.token() == "placeholder-1")
        await source.set(.success("placeholder-2"))
        clock.advance(by: 29)
        #expect(try await memo.token() == "placeholder-1")
        clock.advance(by: 1)
        #expect(try await memo.token() == "placeholder-2")
        #expect(await source.lookups == 2)
    }

    @Test("a failed lookup is not remembered")
    func failureIsNotKept() async throws {
        let source = Source()
        let memo = makeMemo(source)
        await source.set(.failure(.auth))

        await #expect(throws: AdapterError.auth) { try await memo.token() }
        await source.set(.success("placeholder-1"))

        #expect(try await memo.token() == "placeholder-1")
        #expect(await source.lookups == 2)
    }

    @Test("a token that may not be kept is looked up every time")
    func notKept() async throws {
        let source = Source()
        let memo = TokenMemo(lifetime: 30, now: Date.init) { (try await source.token(), false) }

        #expect(try await memo.token() == "placeholder-1")
        await source.set(.success("placeholder-2"))

        #expect(try await memo.token() == "placeholder-2")
        #expect(await source.lookups == 2)
    }
}
