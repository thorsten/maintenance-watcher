import Foundation
import MaintenanceCore

// Wording for model values. Display only; decisions stay in the core.

extension UpdatePullRequest {
    /// One line for the row: `symfony/console 7.3.1 → 7.3.2`, `4 packages`, or the title when nothing was parsed.
    var summary: String {
        guard let first = updates.first else { return title }
        guard updates.count == 1 else { return "\(updates.count) packages" }
        return first.summary
    }
}

extension UpdatePullRequest {
    /// The age in the shortest readable form: `40m`, `5h`, `2d`, `3w`, `4mo`.
    func age(now: Date = Date()) -> String {
        let minutes = max(Int(now.timeIntervalSince(createdAt) / 60), 0)
        switch minutes {
        case ..<60: return "\(minutes)m"
        case ..<(48 * 60): return "\(minutes / 60)h"
        case ..<(14 * 24 * 60): return "\(minutes / (24 * 60))d"
        case ..<(9 * 7 * 24 * 60): return "\(minutes / (7 * 24 * 60))w"
        default: return "\(minutes / (30 * 24 * 60))mo"
        }
    }
}

enum RefreshAge {
    /// How long ago the list was fetched: `just now`, `3 min ago`, `2 h ago`, `4 d ago`.
    static func text(since date: Date, now: Date = Date()) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        switch minutes {
        case ..<1: return "just now"
        case ..<60: return "\(minutes) min ago"
        case ..<(48 * 60): return "\(minutes / 60) h ago"
        default: return "\(minutes / (24 * 60)) d ago"
        }
    }
}

extension PackageUpdate {
    /// `symfony/console 7.3.1 → 7.3.2`
    var summary: String {
        switch (from, to) {
        case (let from?, let to?): "\(name) \(from) → \(to)"
        case (nil, let to?): "\(name) → \(to)"
        default: name
        }
    }
}

extension UpdateType {
    var label: String { rawValue }
}

extension Origin {
    var label: String {
        switch self {
        case .dependabot: "Dependabot"
        case .renovate: "Renovate"
        case .agent: "Agent"
        case .unknown: "Other"
        }
    }
}

extension CIStatus {
    var label: String {
        switch self {
        case .passing: "CI passing"
        case .failing: "CI failing"
        case .pending: "CI pending"
        case .none: "No CI"
        }
    }

    var symbolName: String {
        switch self {
        case .passing: "checkmark.circle"
        case .failing: "xmark.octagon"
        case .pending: "clock"
        case .none: "minus.circle"
        }
    }
}

extension AdapterError {
    /// One clear line for the popover. Never contains a token.
    var message: String {
        switch self {
        case .auth: "Not signed in. Run `gh auth login` in a terminal, then refresh."
        case .rateLimited: "Rate limit reached. The next refresh waits for the reset."
        case .network: "The hosting platform cannot be reached."
        case .unexpected(let detail): detail
        }
    }
}
