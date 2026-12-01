import Foundation
import MaintenanceCore
import Testing

@Suite("Refresh policy (F8)")
struct RefreshPolicyTests {
    private let now = Fixtures.now

    private func budget(remaining: Int, resetIn seconds: TimeInterval) -> RateLimitStatus {
        RateLimitStatus(limit: 5000, remaining: remaining, resetAt: now.addingTimeInterval(seconds))
    }

    private func delay(
        interval: TimeInterval = 300, rateLimit: RateLimitStatus? = nil, lastError: AdapterError? = nil
    ) -> TimeInterval {
        RefreshPolicy.delay(interval: interval, rateLimit: rateLimit, lastError: lastError, now: now)
    }

    @Test("the default is five minutes and the minimum one minute")
    func interval() {
        #expect(RefreshPolicy.defaultInterval == 300)
        #expect(delay() == 300)
        #expect(delay(interval: 60) == 60)
        #expect(delay(interval: 10) == 60)
        #expect(delay(interval: 0) == 60)
        #expect(delay(interval: 3600) == 3600)
    }

    @Test("a healthy budget and other errors do not change the interval")
    func unchanged() {
        #expect(delay(rateLimit: budget(remaining: 4000, resetIn: 1800)) == 300)
        #expect(delay(rateLimit: budget(remaining: 500, resetIn: 1800)) == 300)
        #expect(delay(lastError: .network) == 300)
        #expect(delay(lastError: .auth) == 300)
        #expect(delay(lastError: .unexpected("x")) == 300)
    }

    @Test("a low budget waits for the reset, but no longer than three intervals")
    func lowBudget() {
        #expect(delay(rateLimit: budget(remaining: 499, resetIn: 400)) == 405)
        #expect(delay(rateLimit: budget(remaining: 0, resetIn: 3000)) == 900)
        // The reset is closer than the next regular refresh anyway.
        #expect(delay(rateLimit: budget(remaining: 10, resetIn: 30)) == 300)
        // A reset time in the past is stale information.
        #expect(delay(rateLimit: budget(remaining: 10, resetIn: -5)) == 300)
    }

    @Test("after a rate-limit answer the next refresh waits until the reset time")
    func rateLimited() {
        #expect(delay(lastError: .rateLimited(resetAt: now.addingTimeInterval(2000))) == 2005)
        #expect(delay(lastError: .rateLimited(resetAt: now.addingTimeInterval(20))) == 300)
        #expect(delay(lastError: .rateLimited(resetAt: nil)) == 300)
        // The error decides, whatever the last known budget says.
        let error = AdapterError.rateLimited(resetAt: now.addingTimeInterval(2000))
        #expect(delay(rateLimit: budget(remaining: 4000, resetIn: 100), lastError: error) == 2005)
    }

    @Test("reports when the next refresh waits longer than configured")
    func isStretched() {
        func stretched(rateLimit: RateLimitStatus? = nil, lastError: AdapterError? = nil) -> Bool {
            RefreshPolicy.isStretched(interval: 300, rateLimit: rateLimit, lastError: lastError, now: now)
        }

        #expect(!stretched())
        #expect(!stretched(rateLimit: budget(remaining: 4000, resetIn: 1800)))
        #expect(stretched(rateLimit: budget(remaining: 100, resetIn: 1800)))
        #expect(stretched(lastError: .rateLimited(resetAt: now.addingTimeInterval(900))))
        #expect(!stretched(lastError: .network))
    }

    private func lowAccount(resetIn seconds: TimeInterval) -> AccountState {
        AccountState(rateLimit: budget(remaining: 10, resetIn: seconds))
    }

    private func limitedAccount(resetIn seconds: TimeInterval) -> AccountState {
        AccountState(error: .rateLimited(resetAt: now.addingTimeInterval(seconds)))
    }

    private func delay(accounts: [AccountState]) -> TimeInterval {
        RefreshPolicy.delay(interval: 300, accounts: accounts, now: now)
    }

    @Test("without accounts the interval applies")
    func noAccounts() {
        #expect(delay(accounts: []) == 300)
        #expect(!RefreshPolicy.isStretched(interval: 300, accounts: [], now: now))
    }

    @Test("one account low on budget does not slow down the others")
    func oneAccountLow() {
        #expect(delay(accounts: [lowAccount(resetIn: 800), AccountState()]) == 300)
    }

    @Test("when every account is low the schedule is stretched")
    func everyAccountLow() {
        let accounts = [lowAccount(resetIn: 800), lowAccount(resetIn: 400)]
        #expect(delay(accounts: accounts) == 405)
        #expect(RefreshPolicy.isStretched(interval: 300, accounts: accounts, now: now))
    }

    @Test("a skipped account ends the wait at its reset")
    func skippedAccountCapsTheWait() {
        #expect(delay(accounts: [limitedAccount(resetIn: 100), lowAccount(resetIn: 800)]) == 300)
        #expect(delay(accounts: [limitedAccount(resetIn: 400), lowAccount(resetIn: 800)]) == 405)
    }

    @Test("when every account is rate-limited the next pass waits for the earliest reset")
    func everyAccountRateLimited() {
        let accounts = [limitedAccount(resetIn: 900), limitedAccount(resetIn: 400)]
        #expect(delay(accounts: accounts) == 405)
        #expect(RefreshPolicy.isStretched(interval: 300, accounts: accounts, now: now))
    }

    @Test("an error that is not about the rate limit changes nothing")
    func otherErrorChangesNothing() {
        #expect(delay(accounts: [AccountState(error: .network)]) == 300)
    }
}
