import Foundation

struct EngineStatusThrottle {
    enum Decision: Equatable { case deliverNow, schedule(at: TimeInterval), none }

    private let interval: TimeInterval
    private var lastDelivery: TimeInterval?
    private var pendingAt: TimeInterval?

    init(interval: TimeInterval) {
        precondition(interval >= 0)
        self.interval = interval
    }

    mutating func submit(now: TimeInterval, urgent: Bool) -> Decision {
        if urgent || lastDelivery == nil || now >= lastDelivery! + interval {
            lastDelivery = now
            pendingAt = nil
            return .deliverNow
        }
        guard pendingAt == nil else { return .none }
        let deadline = lastDelivery! + interval
        pendingAt = deadline
        return .schedule(at: deadline)
    }

    mutating func fire(now: TimeInterval) -> Bool {
        guard let pendingAt, now >= pendingAt else { return false }
        self.pendingAt = nil
        lastDelivery = now
        return true
    }
}
