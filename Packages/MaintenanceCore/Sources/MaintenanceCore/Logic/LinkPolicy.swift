import Foundation

/// Which links the app may open in the browser: only `https` addresses on the configured host.
///
/// Pull request data is untrusted input. A link to anywhere else is never opened and never copied.
public enum LinkPolicy {
    public static func allows(_ url: URL, host: String) -> Bool {
        guard !host.isEmpty, url.scheme?.lowercased() == "https" else { return false }
        return url.host?.lowercased() == host.lowercased() && url.user == nil && url.password == nil
    }

    /// As `allows(_:host:)`, and, when `firstPathSegment` is set, the URL's first path segment must equal it
    /// without case. The segment is compared as written, not decoded. A platform that shares one host between
    /// many tenants names the tenant first in the path.
    public static func allows(_ url: URL, host: String, firstPathSegment: String?) -> Bool {
        guard allows(url, host: host) else { return false }
        guard let firstPathSegment else { return true }
        guard !firstPathSegment.isEmpty,
            let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath
        else { return false }
        let first = path.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true).first
        return first.map { $0.lowercased() == firstPathSegment.lowercased() } ?? false
    }
}
