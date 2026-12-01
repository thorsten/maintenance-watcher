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

    /// Seconds from `now` until the next scheduled refresh over several accounts.
    ///
    /// An account whose reset lies ahead is skipped by the refresh; all others are asked. The next pass comes
    /// when the first asked account wants it, but not later than the earliest reset of a skipped account, and
    /// never sooner than the interval. Without an asked account it waits for that earliest reset.
    public static func delay(
        interval configured: TimeInterval,
        accounts: [AccountState],
        now: Date
    ) -> TimeInterval {
        let interval = interval(configured)
        var asked: [TimeInterval] = []
        var earliestReset: Date?
        for account in accounts {
            if case .rateLimited(let resetAt?) = account.error, resetAt > now {
                earliestReset = min(earliestReset ?? resetAt, resetAt)
            } else {
                asked.append(
                    delay(interval: configured, rateLimit: account.rateLimit, lastError: account.error, now: now))
            }
        }
        let untilReset = earliestReset.map { $0.timeIntervalSince(now) + margin }
        switch (asked.min(), untilReset) {
        case (let smallest?, let untilReset?): return max(interval, min(smallest, untilReset))
        case (let smallest?, nil): return smallest
        case (nil, let untilReset?): return max(interval, untilReset)
        case (nil, nil): return interval
        }
    }

    /// True when the next refresh over several accounts waits longer than configured.
    public static func isStretched(interval configured: TimeInterval, accounts: [AccountState], now: Date) -> Bool {
        delay(interval: configured, accounts: accounts, now: now) > interval(configured)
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
