import Foundation

/// Balde de fichas: aceita rajadas curtas e limita o ritmo contínuo.
struct RateLimiter {
    let perSecond: Double
    let burst: Double
    private var tokens: Double
    private var last: Date?

    init(perSecond: Double, burst: Double) {
        self.perSecond = perSecond
        self.burst = burst
        tokens = burst
    }

    mutating func allow(now: Date) -> Bool {
        if let last {
            tokens = min(burst, tokens + max(0, now.timeIntervalSince(last)) * perSecond)
        }
        last = now
        guard tokens >= 1 else { return false }
        tokens -= 1
        return true
    }
}
