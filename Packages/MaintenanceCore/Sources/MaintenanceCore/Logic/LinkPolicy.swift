import Foundation

/// Which links the app may open in the browser: only `https` addresses on the configured host, without a port
/// (an account's host never has one, and `:443` is refused too).
///
/// Pull request data is untrusted input. A link to anywhere else is never opened and never copied.
public enum LinkPolicy {
    public static func allows(_ url: URL, host: String) -> Bool {
        guard !host.isEmpty, url.scheme?.lowercased() == "https", url.port == nil else { return false }
        return url.host?.lowercased() == host.lowercased() && url.user == nil && url.password == nil
    }

    /// As `allows(_:host:)`, and, when `firstPathSegment` is set, the URL's first path segment must equal it
    /// without case. A platform that shares one host between many tenants names the tenant first in the path.
    ///
    /// The encoded path is checked, because a browser normalises it before it opens the link: a URL is refused
    /// when it has a backslash (also as `%5C`), an empty segment other than one trailing, or a segment
    /// that is `.` or `..` after decoding, so that `/tenant/../other/` cannot lead out of the tenant.
    public static func allows(_ url: URL, host: String, firstPathSegment: String?) -> Bool {
        guard allows(url, host: host) else { return false }
        guard let firstPathSegment else { return true }
        guard !firstPathSegment.isEmpty,
            let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath,
            path.hasPrefix("/"), !path.contains("\\"), !path.lowercased().contains("%5c")
        else { return false }
        var segments = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if segments.count > 1, segments.last == "" { segments.removeLast() }
        guard segments.count == 1 || !segments.contains(""), let first = segments.first, !first.isEmpty else {
            return false
        }
        let decoded = segments.map { $0.removingPercentEncoding ?? $0 }
        guard !decoded.contains(where: { $0 == "." || $0 == ".." }) else { return false }
        return first.lowercased() == firstPathSegment.lowercased()
    }
}
