import Foundation
import Testing

@testable import AdapterSupport

@Suite("GraphQLRequest")
struct GraphQLRequestTests {
    @Test("a request with one value of every kind encodes to the body the clients send")
    func encodesEveryValueKind() throws {
        let request = GraphQLRequest(
            query: "query($a: String) { x }",
            variables: [
                "text": .string("abc"), "number": .int(7), "list": .strings(["a", "b"]), "nothing": .null,
            ])

        let data = try JSONEncoder().encode(request)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let variables = try #require(object["variables"] as? [String: Any])

        #expect(object["query"] as? String == "query($a: String) { x }")
        #expect(object.count == 2)
        #expect(variables["text"] as? String == "abc")
        #expect(variables["number"] as? Int == 7)
        #expect(variables["list"] as? [String] == ["a", "b"])
        #expect(variables["nothing"] is NSNull)
        #expect(variables.count == 4)
    }

    @Test("an empty variable map encodes to an empty object")
    func encodesNoVariables() throws {
        let data = try JSONEncoder().encode(GraphQLRequest(query: "q", variables: [:]))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect((object["variables"] as? [String: Any])?.isEmpty == true)
    }
}
