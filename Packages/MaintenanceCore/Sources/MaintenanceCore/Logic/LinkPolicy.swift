import Foundation

/// Which links the app may open in the browser: only `https` addresses on the configured host.
///
/// Pull request data is untrusted input. A link to anywhere else is never opened and never copied.
public enum LinkPolicy {
    public static func allows(_ url: URL, host: String) -> Bool {
        guard !host.isEmpty, url.scheme?.lowercased() == "https" else { return false }
        return url.host?.lowercased() == host.lowercased() && url.user == nil && url.password == nil
    }
}
