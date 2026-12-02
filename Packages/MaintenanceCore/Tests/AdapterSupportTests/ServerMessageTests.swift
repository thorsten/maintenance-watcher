import Testing

@testable import AdapterSupport

@Suite("ServerMessage")
struct ServerMessageTests {
    @Test("one line is returned unchanged")
    func oneLine() {
        #expect(ServerMessage.shortened("Bad credentials") == "Bad credentials")
    }

    @Test("several lines give the first")
    func firstLine() {
        #expect(ServerMessage.shortened("first\nsecond\r\nthird") == "first")
    }

    @Test("200 characters stay, 201 are cut to 200 plus an ellipsis")
    func cutsAtTwoHundred() {
        let exact = String(repeating: "a", count: 200)

        #expect(ServerMessage.shortened(exact) == exact)
        #expect(ServerMessage.shortened(exact + "b") == exact + "…")
    }

    @Test("an empty message gives an empty string")
    func empty() {
        #expect(ServerMessage.shortened("") == "")
    }
}
