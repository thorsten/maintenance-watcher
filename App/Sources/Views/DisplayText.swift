import MaintenanceCore

// Wording for model values. Display only; decisions stay in the core.

extension UpdatePullRequest {
    /// One line for the row: `symfony/console 7.3.1 → 7.3.2`, `4 packages`, or the title when nothing was parsed.
    var summary: String {
        guard let first = updates.first else { return title }
        guard updates.count == 1 else { return "\(updates.count) packages" }
        switch (first.from, first.to) {
        case (let from?, let to?): return "\(first.name) \(from) → \(to)"
        case (nil, let to?): return "\(first.name) → \(to)"
        default: return first.name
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
