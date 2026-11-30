import Foundation

/// When the next scheduled refresh is due (F8), and how the rate limit stretches that.
public enum RefreshPolicy {
    public static let defaultInterval: TimeInterval = 5 * 60
    public static let minimumInterval: TimeInterval = 60
    /// A low budget stretches the interval by this factor at most.
    static let stretchFactor: Double = 3
    /// Waiting ends a little after the reset, so the first request does not hit the old window.
    static let margin: TimeInterval = 5

    /// The interval the owner configured, never below the minimum.
    public static func interval(_ configured: TimeInterval) -> TimeInterval {
        max(configured, minimumInterval)
    }

    /// Seconds from `now` until the next scheduled refresh.
    ///
    /// - After a rate-limit answer: not before the reset time.
    /// - While the budget is low: until the reset, but no longer than three intervals.
    /// - Otherwise: the configured interval.
    public static func delay(
        interval configured: TimeInterval,
        rateLimit: RateLimitStatus?,
        lastError: AdapterError?,
        now: Date
    ) -> TimeInterval {
        let interval = interval(configured)
        if case .rateLimited(let resetAt) = lastError {
            guard let resetAt else { return interval }
            return max(interval, resetAt.timeIntervalSince(now) + margin)
        }
        if let rateLimit, rateLimit.isLow, rateLimit.resetAt > now {
            let untilReset = rateLimit.resetAt.timeIntervalSince(now) + margin
            return max(interval, min(untilReset, interval * stretchFactor))
        }
        return interval
    }

    /// True when the next refresh waits longer than configured; the popover shows a note then.
    public static func isStretched(
        interval configured: TimeInterval,
        rateLimit: RateLimitStatus?,
        lastError: AdapterError?,
        now: Date
    ) -> Bool {
        delay(interval: configured, rateLimit: rateLimit, lastError: lastError, now: now) > interval(configured)
    }
}
