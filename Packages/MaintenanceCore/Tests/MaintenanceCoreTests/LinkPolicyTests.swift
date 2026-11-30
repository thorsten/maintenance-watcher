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
    ]

    @Test("only https links on the configured host are allowed", arguments: cases)
    func allows(_ testCase: Case) throws {
        let url = try #require(URL(string: testCase.url))

        #expect(LinkPolicy.allows(url, host: testCase.host) == testCase.allowed)
    }
}
