import Testing

@testable import MaintenanceCore

@Suite("Host names")
struct HostNameTests {
    @Test(
        "a host is letters, digits, dots and hyphens, and starts with a letter or a digit",
        arguments: ["github.com", "ghe.example.com", "gitlab-01.intern", "10.0.0.5", "localhost"])
    func valid(_ host: String) {
        #expect(HostName.isValid(host))
    }

    @Test(
        "anything else is no host: an option, a port, a path, a user, blanks, other alphabets",
        arguments: [
            "", "-hostname", "--help", ".example.com", "example.com:8443", "example.com/path", "user@example.com",
            "exam ple.com", "example.com\n", "https://example.com", "exämple.com", "example.com?x=1", "[::1]",
        ])
    func invalid(_ host: String) {
        #expect(!HostName.isValid(host))
    }
}
