import Foundation

struct TapRecoveryPolicy {
    enum Trigger: Equatable {
        case disabledByTimeout
        case disabledByUserInput
        case healthCheckFoundDisabled
    }

    enum TearDownReason: Equatable {
        case permissionLost
        case rearmBudgetExhausted
    }

    enum Decision: Equatable {
        case reenable
        case tearDown(TearDownReason)
    }

    private let limit: Int

    private let window: TimeInterval

    private var rearms: [TimeInterval] = []

    init(limit: Int = Timings.tapRearmLimit,
         window: TimeInterval = Timings.tapRearmWindow) {
        self.limit = limit
        self.window = window
    }

    mutating func decide(_ trigger: Trigger, permissionsGranted: Bool,
                         now: TimeInterval) -> Decision {
        pruneBefore(now)
        guard permissionsGranted else { return .tearDown(.permissionLost) }
        guard rearms.count < limit else { return .tearDown(.rearmBudgetExhausted) }
        rearms.append(now)
        return .reenable
    }

    func onHealthTick(permissionsGranted: Bool) -> Decision? {
        permissionsGranted ? nil : .tearDown(.permissionLost)
    }

    private mutating func pruneBefore(_ now: TimeInterval) {
        let leftEdge = now - window
        rearms.removeAll { $0 <= leftEdge }
    }
}
