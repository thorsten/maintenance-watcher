import Foundation
import Testing

@testable import AdapterSupport

@Suite("Request tally")
struct RequestTallyTests {
    @Test("requests are counted for the refresh they belong to, child tasks included")
    func countsItsOwn() async {
        async let first = RequestTally.counting {
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<5 {
                    group.addTask {
                        await Task.yield()
                        RequestTally.note()
                    }
                }
            }
        }
        async let second = RequestTally.counting {
            RequestTally.note()
            await Task.yield()
            RequestTally.note()
        }

        #expect(await first.requests == 5)
        #expect(await second.requests == 2)
    }

    @Test("a tally inside another counts for itself only, and a request outside of any is not counted")
    func nestedAndOutside() async {
        RequestTally.note()
        let outer = await RequestTally.counting {
            RequestTally.note()
            return await RequestTally.counting { RequestTally.note() }.requests
        }

        #expect(outer.result == 1)
        #expect(outer.requests == 1)
    }

    @Test("the result and an error pass through")
    func passesThrough() async {
        struct Failed: Error {}

        #expect(await RequestTally.counting { 7 }.result == 7)
        await #expect(throws: Failed.self) { try await RequestTally.counting { throw Failed() } }
    }
}
