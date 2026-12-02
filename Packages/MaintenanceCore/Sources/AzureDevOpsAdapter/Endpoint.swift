import Foundation

/// One GET. No method, no body: the type cannot express a write.
struct Endpoint: Hashable, Sendable {
    /// Raw segments after the organisation. The client encodes each one, so a segment never splits into two.
    var path: [String]
    /// The query items, `api-version` included.
    var query: [URLQueryItem]
}
