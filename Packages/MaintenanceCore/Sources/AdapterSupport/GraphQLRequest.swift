/// The body of a GraphQL request.
package struct GraphQLRequest: Encodable {
    package var query: String
    package var variables: [String: GraphQLValue]

    package init(query: String, variables: [String: GraphQLValue]) {
        self.query = query
        self.variables = variables
    }
}

/// The variable types the adapters' queries use.
package enum GraphQLValue: Encodable, Hashable {
    case string(String)
    case int(Int)
    case strings([String])
    case null

    package func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .strings(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}
