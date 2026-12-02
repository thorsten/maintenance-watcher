import Foundation
import Testing

@testable import AdapterSupport

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@Suite("RedirectRefusal")
struct RedirectRefusalTests {
    @Test("a redirect policy follows nothing, to another host or to the same one")
    func noRedirectPolicy() throws {
        let elsewhere = URLRequest(url: try #require(URL(string: "https://evil.example.org/api/graphql")))
        let sameHost = URLRequest(url: try #require(URL(string: "https://host.example.com/other")))

        #expect(RedirectRefusal.followUp(for: elsewhere) == nil)
        #expect(RedirectRefusal.followUp(for: sameHost) == nil)
    }

    @Test("the delegate answers a redirect with no request at all")
    func delegateRefusesRedirect() throws {
        let url = try #require(URL(string: "https://host.example.com/api/graphql"))
        let target = URLRequest(url: try #require(URL(string: "https://evil.example.org/x")))
        let response = try #require(
            HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: nil))
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: url)
        let captured = Captured()

        RedirectRefusal().urlSession(
            session, task: task, willPerformHTTPRedirection: response, newRequest: target,
            completionHandler: { captured.record($0) })

        #expect(captured.calls == 1)
        #expect(captured.last == nil)
    }
}

private final class Captured: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [URLRequest?] = []

    func record(_ request: URLRequest?) { lock.withLock { requests.append(request) } }
    var calls: Int { lock.withLock { requests.count } }
    var last: URLRequest? { lock.withLock { requests.last ?? nil } }
}
