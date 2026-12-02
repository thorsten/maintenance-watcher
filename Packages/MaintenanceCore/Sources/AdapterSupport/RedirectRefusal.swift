import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The token goes only to the configured host, so a redirect is never followed: the 3xx answer is the result.
package final class RedirectRefusal: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    package override init() { super.init() }

    /// The request to send after a redirect: none, whatever the target.
    package static func followUp(for redirect: URLRequest) -> URLRequest? { nil }

    package func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(RedirectRefusal.followUp(for: request))
    }
}
