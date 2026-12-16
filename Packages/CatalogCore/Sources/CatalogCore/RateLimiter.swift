import Foundation

/// Token bucket: short bursts are fine, the long-run rate stays under Discogs' 60 a minute.
public actor RateLimiter {
    private let capacity: Double
    private let perSecond: Double
    private var tokens: Double
    private var last: Date

    public init(capacity: Double, perSecond: Double) {
        self.capacity = capacity; self.perSecond = perSecond
        tokens = capacity; last = Date()
    }

    public func take() async {
        while true {
            let now = Date()
            tokens = min(capacity, tokens + now.timeIntervalSince(last) * perSecond)
            last = now
            if tokens >= 1 { tokens -= 1; return }
            await sleepSeconds((1 - tokens) / perSecond)
        }
    }
}
