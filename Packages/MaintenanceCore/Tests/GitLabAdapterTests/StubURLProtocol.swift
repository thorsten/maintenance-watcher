import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// One scripted conversation. Every request is recorded and gets the first remaining answer.
final class Stub: @unchecked Sendable {
    enum Answer {
        case http(status: Int = 200, headers: [String: String] = [:], body: Data)
        case failure(URLError.Code)
        /// A response that is not an `HTTPURLResponse`.
        case notHTTP
        /// The server redirects the request to `location`.
        case redirect(status: Int = 302, location: String)
    }

    struct Request {
        var method: String
        var url: URL
        var authorization: String?
        var contentType: String?
        var query: String
        var variables: [String: Any]
    }

    private let lock = NSLock()
    private var answers: [Answer]
    /// When set, answers every request in place of the script, whatever order requests arrive in.
    private let respond: (@Sendable (Request) -> Answer)?
    private var recorded: [Request] = []
    /// Not a credential. It is unique per stub, and the stub finds its requests by it: the client puts
    /// it into the Authorization header, which reaches a `URLProtocol` on every platform.
    let token = "t0ken-not-a-real-credential-\(UUID().uuidString)"

    /// How long every answer takes. With a delay, `maxActive` tells how many requests were in flight at once.
    let delay: TimeInterval
    private var active = 0
    private var highWater = 0

    init(_ answers: [Answer], delay: TimeInterval = 0) {
        self.answers = answers
        self.delay = delay
        respond = nil
        StubURLProtocol.register(self, id: token)
    }

    /// A stub that answers each request from what it asks for: its document and its variables.
    init(delay: TimeInterval = 0, respond: @escaping @Sendable (Request) -> Answer) {
        answers = []
        self.delay = delay
        self.respond = respond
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
        let respond = self.respond
        return lock.withLock {
            recorded.append(request)
            active += 1
            highWater = max(highWater, active)
            if let respond { return respond(request) }
            // No answer left means the client sent a request the test did not expect.
            guard !answers.isEmpty else { return .http(status: 599, body: Data()) }
            return answers.removeFirst()
        }
    }
}

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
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
                StubURLProtocol.stubs[String(authorization.dropFirst("Bearer ".count))]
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
            contentType: request.value(forHTTPHeaderField: "Content-Type"),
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
            // Linux the 302 is only delivered; the delegate itself is covered by a direct call in the tests.
            #if !canImport(FoundationNetworking)
                client?.urlProtocol(self, wasRedirectedTo: followUp, redirectResponse: response)
            #endif
            // When the client declines the redirect, the 302 answer itself is the result.
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        case .notHTTP:
            let response = URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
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
