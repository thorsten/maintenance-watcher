import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// One scripted conversation. Every request is recorded and gets the first remaining answer that fits it.
///
/// An answer that carries data fits only the query it answers; the adapter sends some requests at the
/// same time, so their order is not fixed. An answer without data (an error) fits any request, unless it
/// is addressed with `.to`.
final class Stub: @unchecked Sendable {
    enum Kind: String {
        case viewer = "query Viewer"
        case candidates = "query Candidates"
        case details = "query Details"
        case comments = "query AgentComments"
        case alerts = "query SecurityAlerts"

        init?(query: String) {
            guard
                let kind = [Kind.viewer, .candidates, .details, .comments, .alerts].first(where: {
                    query.hasPrefix($0.rawValue)
                })
            else { return nil }
            self = kind
        }
    }

    indirect enum Answer {
        case http(status: Int = 200, headers: [String: String] = [:], body: Data)
        case failure(URLError.Code)
        /// The answer is only given to a request of this kind.
        case to(Kind, Answer)
        /// The server redirects the request to `location`.
        case redirect(status: Int = 302, location: String)

        /// The kind of query this answer belongs to, read from the data it carries.
        var kind: Kind? {
            switch self {
            case .to(let kind, _): return kind
            case .failure, .redirect: return nil
            case .http(_, _, let body):
                let root = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
                guard let data = root?["data"] as? [String: Any] else { return nil }
                if data["viewer"] != nil { return .viewer }
                if data["search"] != nil { return .candidates }
                if let nodes = data["nodes"] as? [Any] {
                    // Both answers are lists of pull requests; only one of them carries comments.
                    let isComments = nodes.contains { ($0 as? [String: Any])?["comments"] != nil }
                    return isComments ? .comments : .details
                }
                return data.keys.contains { $0.hasPrefix("r") && $0 != "rateLimit" } ? .alerts : nil
            }
        }

        var unwrapped: Answer {
            if case .to(_, let answer) = self { return answer.unwrapped }
            return self
        }
    }

    struct Request {
        var method: String
        var url: URL
        var authorization: String?
        var query: String
        var variables: [String: Any]
    }

    private let lock = NSLock()
    private var answers: [Answer]
    private var recorded: [Request] = []
    /// Not a credential. It is unique per stub, and the stub finds its requests by it: the adapter puts
    /// it into the Authorization header, which reaches a `URLProtocol` on every platform.
    let token = "test-token-not-a-real-credential-\(UUID().uuidString)"

    /// How long every answer takes. With a delay, `maxActive` tells how many requests were in flight at once.
    let delay: TimeInterval
    private var active = 0
    private var highWater = 0

    init(_ answers: [Answer], delay: TimeInterval = 0) {
        self.answers = answers
        self.delay = delay
        StubURLProtocol.register(self, id: token)
    }

    deinit {
        StubURLProtocol.unregister(id: token)
    }

    var requests: [Request] {
        lock.withLock { recorded }
    }

    /// The largest number of requests that waited for their answer at the same time.
    var maxActive: Int {
        lock.withLock { highWater }
    }

    fileprivate func finished() {
        lock.withLock { active -= 1 }
    }

    func append(_ answer: Answer) {
        lock.withLock { answers.append(answer) }
    }

    /// A session whose requests all end up in this stub.
    var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    fileprivate func next(for request: Request) -> Answer {
        lock.withLock {
            recorded.append(request)
            active += 1
            highWater = max(highWater, active)
            let kind = Kind(query: request.query)
            // No fitting answer means the adapter sent a request the test did not expect.
            guard let index = answers.firstIndex(where: { $0.kind == nil || $0.kind == kind }) else {
                return .http(status: 599, body: Data())
            }
            return answers.remove(at: index).unwrapped
        }
    }
}

final class StubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var stubs: [String: Stub] = [:]

    static func register(_ stub: Stub, id: String) {
        lock.withLock { stubs[id] = stub }
    }

    static func unregister(id: String) {
        lock.withLock { stubs[id] = nil }
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url,
            let authorization = request.value(forHTTPHeaderField: "Authorization"),
            let stub = StubURLProtocol.lock.withLock({
                StubURLProtocol.stubs[String(authorization.dropFirst("bearer ".count))]
            })
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let body = (try? JSONSerialization.jsonObject(with: bodyData())) as? [String: Any] ?? [:]
        let recorded = Stub.Request(
            method: request.httpMethod ?? "",
            url: url,
            authorization: request.value(forHTTPHeaderField: "Authorization"),
            query: body["query"] as? String ?? "",
            variables: body["variables"] as? [String: Any] ?? [:]
        )
        let answer = stub.next(for: recorded)
        guard stub.delay > 0 else {
            deliver(answer, for: url, from: stub)
            return
        }
        // On Linux neither a `URLProtocol` nor an answer is `Sendable`. Both are handed over once and
        // not touched here again.
        let handover = Handover(loader: self, answer: answer)
        DispatchQueue.global().asyncAfter(deadline: .now() + stub.delay) {
            handover.loader.deliver(handover.answer, for: url, from: stub)
        }
    }

    private struct Handover: @unchecked Sendable {
        let loader: StubURLProtocol
        let answer: Stub.Answer
    }

    private func deliver(_ answer: Stub.Answer, for url: URL, from stub: Stub) {
        // The request counts as in flight until its answer is on the way.
        stub.finished()
        switch answer {
        case .redirect(let status, let location):
            guard let target = URL(string: location),
                let response = HTTPURLResponse(
                    url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Location": location])
            else { return }
            // Like a real server: the follow-up request carries the headers of the original one.
            var followUp = URLRequest(url: target)
            followUp.httpMethod = request.httpMethod
            followUp.allHTTPHeaderFields = request.allHTTPHeaderFields
            // swift-corelibs-foundation stops with a fatal error when a protocol reports a redirect, so on
            // Linux the 302 is only delivered; the delegate itself is covered in AdapterSupportTests.
            #if !canImport(FoundationNetworking)
                client?.urlProtocol(self, wasRedirectedTo: followUp, redirectResponse: response)
            #endif
            // When the client declines the redirect, the 302 answer itself is the result.
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        case .to:
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .http(let status, let headers, let data):
            guard
                let response = HTTPURLResponse(
                    url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)
            else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    /// Inside a `URLProtocol` the body arrives as a stream.
    private func bodyData() -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

/// A clock that tests move by hand.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) {
        current = start
    }

    var now: Date {
        lock.withLock { current }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { current = current.addingTimeInterval(seconds) }
    }
}
