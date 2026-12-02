import Foundation
import MaintenanceCore
import Testing

@Suite("Link policy")
struct LinkPolicyTests {
    struct Case: CustomTestStringConvertible, Sendable {
        var url: String
        var host = "github.com"
        var allowed: Bool
        var testDescription: String { "\(url) on \(host)" }
    }

    static let cases: [Case] = [
        Case(url: "https://github.com/acme/storefront/pull/412", allowed: true),
        Case(url: "HTTPS://GitHub.com/acme/storefront/pull/412", allowed: true),
        Case(url: "https://github.example.com/acme/x/pull/1", host: "github.example.com", allowed: true),
        Case(url: "http://github.com/acme/storefront/pull/412", allowed: false),
        Case(url: "https://evil.example.com/acme/storefront/pull/412", allowed: false),
        Case(url: "https://github.com.evil.example.com/pull/1", allowed: false),
        Case(url: "https://evil.example.com/github.com/pull/1", allowed: false),
        Case(url: "https://github.com@evil.example.com/pull/1", allowed: false),
        Case(url: "https://user:secret@github.com/acme/x/pull/1", allowed: false),
        Case(url: "https://api.github.com/repos/acme/x", allowed: false),
        Case(url: "file:///etc/passwd", allowed: false),
        Case(url: "javascript:alert(1)", allowed: false),
        Case(url: "x-apple.systempreferences:com.apple.preference.security", allowed: false),
        Case(url: "github.com/acme/x/pull/1", allowed: false),
        Case(url: "https://github.com/acme/x/pull/1", host: "", allowed: false),
        Case(url: "https://github.com:444/a/b/pull/1", allowed: false),
        Case(url: "https://github.com:443/a/b/pull/1", allowed: false),
        Case(url: "https://gitlab.example.com:8443/a/b/-/merge_requests/1", host: "gitlab.example.com", allowed: false),
        Case(url: "https://gitlab.example.com:443/a/b/-/merge_requests/1", host: "gitlab.example.com", allowed: false),
        Case(url: "https://gitlab.example.com/a/b/-/merge_requests/1", host: "gitlab.example.com", allowed: true),
    ]

    @Test("only https links on the configured host are allowed", arguments: cases)
    func allows(_ testCase: Case) throws {
        let url = try #require(URL(string: testCase.url))

        #expect(LinkPolicy.allows(url, host: testCase.host) == testCase.allowed)
    }

    @Test("a first path segment must match without case; nil is the plain host rule")
    func firstPathSegment() throws {
        let pullRequest = "https://dev.azure.com/contoso/P/_git/r/pullrequest/1"
        struct Row {
            let url: String
            let segment: String?
            let allowed: Bool
            init(_ url: String, _ segment: String?, _ allowed: Bool) {
                (self.url, self.segment, self.allowed) = (url, segment, allowed)
            }
        }
        let rows = [
            Row(pullRequest, "contoso", true),
            Row(pullRequest, "Contoso", true),
            Row("https://dev.azure.com/CONTOSO/P/_git/r/pullrequest/1", "contoso", true),
            Row(pullRequest, "other", false),
            Row("https://dev.azure.com/", "contoso", false),
            Row("https://dev.azure.com", "contoso", false),
            Row("https://dev.azure.com/contoso-evil/x", "contoso", false),
            Row("https://dev.azure.com/contoso", "contoso", true),
            Row("https://dev.azure.com/%63ontoso/x", "contoso", false),
            Row("https://evil.example.com/contoso/x", "contoso", false),
            Row("http://dev.azure.com/contoso/x", "contoso", false),
            Row(pullRequest, "", false),
            Row(pullRequest, nil, true),
            Row("https://dev.azure.com/", nil, true),
            Row("https://evil.example.com/x", nil, false),
        ]
        for row in rows {
            let url = try #require(URL(string: row.url))
            #expect(
                LinkPolicy.allows(url, host: "dev.azure.com", firstPathSegment: row.segment) == row.allowed,
                "\(row.url) with \(row.segment ?? "nil")")
        }
    }

    @Test("a path that leaves the first segment, or a port, is refused; encoded names are kept")
    func escapesFromTheSegment() throws {
        let escapes = [
            "https://dev.azure.com/alpha/../gamma/x", "https://dev.azure.com/alpha/%2e%2e/gamma/x",
            "https://dev.azure.com/alpha/%2E%2E/gamma/x", "https://dev.azure.com/alpha/./x/../../gamma",
            "https://dev.azure.com//alpha/x", "https://dev.azure.com/alpha//x",
            "https://dev.azure.com/alpha\\..\\gamma/x", "https://dev.azure.com/alpha/%5C..%5Cgamma",
            "https://dev.azure.com/alpha/%5c..%5cgamma", "https://dev.azure.com:444/alpha/x",
            "https://dev.azure.com:443/alpha/x",
        ]
        let kept = [
            "https://dev.azure.com/alpha/My%20Project/_git/a%2Fb/pullrequest/7", "https://dev.azure.com/alpha/",
            "https://dev.azure.com/alpha", "https://dev.azure.com/Alpha/x",
        ]
        for text in escapes {
            // A text that cannot be a URL at all is refused already.
            guard let url = URL(string: text) else { continue }
            #expect(!LinkPolicy.allows(url, host: "dev.azure.com", firstPathSegment: "alpha"), "\(text)")
        }
        for text in kept {
            let url = try #require(URL(string: text))
            #expect(LinkPolicy.allows(url, host: "dev.azure.com", firstPathSegment: "alpha"), "\(text)")
        }
    }
}
