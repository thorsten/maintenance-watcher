/// Computes the update type from two version strings with semantic-version comparison.
///
/// Values that are not versions (digests, commit hashes, dates) give `.digest` or `.unknown`.
public enum VersionComparison {
    public static func updateType(from: String?, to: String?) -> UpdateType {
        guard let to, let target = Parsed(to) else { return .unknown }
        guard let from, let source = Parsed(from) else {
            // A digest pin without a known previous value is still a digest update.
            if case .digest = target { return .digest }
            return .unknown
        }
        switch (source, target) {
        case (.digest(let old), .digest(let new)):
            return old == new ? .unknown : .digest
        case (.numeric(let old, let oldRest), .numeric(let new, let newRest)):
            if old[0] != new[0] { return .major }
            if old[1] != new[1] { return .minor }
            if old[2] != new[2] || old[3] != new[3] { return .patch }
            // Same numbers: only a pre-release or build suffix changed.
            return oldRest == newRest ? .unknown : .patch
        default:
            return .unknown
        }
    }

    private enum Parsed {
        /// Up to four numeric components, padded with zeros, and whatever follows them.
        case numeric([Int], rest: String)
        case digest(String)

        init?(_ raw: String) {
            let value = Parsed.normalised(raw)
            guard !value.isEmpty else { return nil }
            if Parsed.looksLikeDate(value) { return nil }
            if let numeric = Parsed.numeric(value) {
                self = numeric
            } else if let digest = Parsed.digest(value) {
                self = .digest(digest)
            } else {
                return nil
            }
        }

        /// Strips quotes, range operators and a leading `v`. Of a compound range such as
        /// `<3.0.0,>=2.196.0` it keeps the lower bound, which is the part an update moves.
        private static func normalised(_ raw: String) -> String {
            let cleaned = raw.filter { $0 != "`" && $0 != "\"" && $0 != "'" }
            let parts = cleaned.split { $0 == "," || $0 == " " }.map(String.init)
            let chosen = parts.first { !$0.hasPrefix("<") && !$0.hasPrefix("!") } ?? parts.first ?? ""
            var value = Substring(chosen)
            while let first = value.first, "^~>=<!".contains(first) {
                value = value.dropFirst()
            }
            if let first = value.first, first == "v" || first == "V", value.dropFirst().first?.isNumber == true {
                value = value.dropFirst()
            }
            return String(value)
        }

        /// `2026-11-30` and `20261130` are dates or build numbers, not versions.
        private static func looksLikeDate(_ value: String) -> Bool {
            let digits = value.prefix { $0.isASCII && $0.isNumber }
            if digits.count == 4, value.dropFirst(4).first == "-" { return true }
            return digits.count >= 8 && digits.count == value.count
        }

        private static func numeric(_ value: String) -> Parsed? {
            var components: [Int] = []
            var rest = Substring(value)
            while components.count < 4 {
                let digits = rest.prefix { $0.isASCII && $0.isNumber }
                guard !digits.isEmpty, digits.count <= 9, let number = Int(digits) else { break }
                components.append(number)
                rest = rest.dropFirst(digits.count)
                guard rest.first == ".", rest.dropFirst().first?.isNumber == true else { break }
                rest = rest.dropFirst()
            }
            guard !components.isEmpty else { return nil }
            // What follows the numbers must be a pre-release or build suffix, not more text.
            if let next = rest.first, !"-+.".contains(next) {
                // "1.2.3rc1" style suffixes are accepted; a hex digest such as "3f1c9ab" is not.
                guard components.count >= 2 else { return nil }
            }
            components += Array(repeating: 0, count: 4 - components.count)
            return .numeric(components, rest: String(rest))
        }

        private static func digest(_ value: String) -> String? {
            var hex = Substring(value.lowercased())
            for prefix in ["sha256:", "sha512:", "sha1:"] where hex.hasPrefix(prefix) {
                hex = hex.dropFirst(prefix.count)
            }
            guard (7...128).contains(hex.count), hex.allSatisfy(\.isHexDigit) else { return nil }
            return String(hex)
        }
    }
}

extension UpdateType {
    /// major > minor > patch > digest > unknown.
    var rank: Int {
        switch self {
        case .major: 4
        case .minor: 3
        case .patch: 2
        case .digest: 1
        case .unknown: 0
        }
    }

    /// The highest type of a grouped update; `.unknown` for an empty list.
    public static func highest(of types: [UpdateType]) -> UpdateType {
        types.max { $0.rank < $1.rank } ?? .unknown
    }
}
