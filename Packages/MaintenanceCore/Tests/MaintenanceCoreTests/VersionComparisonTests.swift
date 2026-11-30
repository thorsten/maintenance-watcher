import MaintenanceCore
import Testing

@Suite("Update type calculation")
struct VersionComparisonTests {
    struct Case: CustomTestStringConvertible, Sendable {
        var from: String?
        var to: String?
        var expected: UpdateType
        var testDescription: String { "\(from ?? "nil") → \(to ?? "nil") is \(expected.rawValue)" }
    }

    static let cases: [Case] = [
        // Plain semantic versions
        Case(from: "7.3.1", to: "7.3.2", expected: .patch),
        Case(from: "4.110.0", to: "4.111.0", expected: .minor),
        Case(from: "11.5.0", to: "12.0.0", expected: .major),
        Case(from: "0.69.0", to: "1.0.0", expected: .major),
        Case(from: "0.304.0", to: "0.317.0", expected: .minor),
        // Short and long forms
        Case(from: "6", to: "7", expected: .major),
        Case(from: "17.11", to: "17.12", expected: .minor),
        Case(from: "v1.9.0", to: "v2.1.2", expected: .major),
        Case(from: "v1", to: "v1.2.0", expected: .minor),
        Case(from: "1.2.3.4", to: "1.2.3.5", expected: .patch),
        // Pre-release and build suffixes
        Case(from: "1.0.0-beta.1", to: "1.0.0-beta.2", expected: .patch),
        Case(from: "1.0.0-rc.1", to: "1.0.0", expected: .patch),
        Case(from: "2.0.0rc1", to: "2.0.0", expected: .patch),
        Case(from: "1.2.3+build.1", to: "1.3.0+build.7", expected: .minor),
        // Ranges and requirements
        Case(from: "^1.8.1", to: "^2.0.0", expected: .major),
        Case(from: "~5.111.0", to: "~5.112.0", expected: .minor),
        Case(from: "^26.6.6", to: "^26.6.11", expected: .patch),
        Case(from: ">=0.9", to: ">=0.10.0", expected: .minor),
        Case(from: "==6.0.3", to: "==6.0.4", expected: .patch),
        Case(from: "<3.0.0,>=2.196.0", to: ">=2.202.0,<3.0.0", expected: .minor),
        // Calendar versions compare like any dotted number
        Case(from: "2026.10.23", to: "2026.11.20", expected: .minor),
        Case(from: "24.04", to: "26.04", expected: .major),
        // Digests and commit hashes
        Case(from: "a81b2c4", to: "3f1c9ab", expected: .digest),
        Case(
            from: "sha256:9b7a8f6c1d2e3f405162738495a6b7c8d9e0f1a2b3c4d5e6f708192a3b4c5d6e",
            to: "sha256:1c2d3e4f5061728394a5b6c7d8e9f0a1b2c3d4e5f60718293a4b5c6d7e8f9012",
            expected: .digest
        ),
        Case(
            from: "1bd86f2fdb4b86187fa4059f16f31a3202acc9ea", to: "915412ff23e8b7659517e607487dbeae018f2934",
            expected: .digest
        ),
        Case(from: nil, to: "3f1c9ab", expected: .digest),
        // Not comparable
        Case(from: "2026-11-01", to: "2026-11-30", expected: .unknown),
        Case(from: "20261101", to: "20261130", expected: .unknown),
        Case(from: "latest", to: "stable", expected: .unknown),
        Case(from: "1.2.3", to: "3f1c9ab", expected: .unknown),
        Case(from: "1.2.3", to: "1.2.3", expected: .unknown),
        Case(from: "a81b2c4", to: "a81b2c4", expected: .unknown),
        Case(from: nil, to: "1.2.3", expected: .unknown),
        Case(from: "1.2.3", to: nil, expected: .unknown),
        Case(from: nil, to: nil, expected: .unknown),
        Case(from: "", to: "", expected: .unknown),
        Case(from: "99999999999999999999.1", to: "1.0.0", expected: .unknown),
    ]

    @Test("computes the type from both versions", arguments: cases)
    func updateType(_ testCase: Case) {
        #expect(VersionComparison.updateType(from: testCase.from, to: testCase.to) == testCase.expected)
    }

    @Test("the highest type of a grouped update wins")
    func highest() {
        #expect(UpdateType.highest(of: [.patch, .major, .minor]) == .major)
        #expect(UpdateType.highest(of: [.digest, .patch]) == .patch)
        #expect(UpdateType.highest(of: [.unknown, .digest]) == .digest)
        #expect(UpdateType.highest(of: [.unknown]) == .unknown)
        #expect(UpdateType.highest(of: []) == .unknown)
    }
}
