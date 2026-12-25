import Foundation

enum CommonModeTimer {
    nonisolated static func scheduleOnMain(interval: TimeInterval,
                                           repeats: Bool = true,
                                           block: @escaping @Sendable (Timer) -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: repeats, block: block)
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    nonisolated static func scheduleOnCurrent(interval: TimeInterval,
                                              repeats: Bool = true,
                                              block: @escaping @Sendable (Timer) -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: repeats, block: block)
        RunLoop.current.add(timer, forMode: .common)
        return timer
    }
}
