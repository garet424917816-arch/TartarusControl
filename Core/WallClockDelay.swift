import Foundation

enum WallClockDelay {
    nonisolated static func deadline(after seconds: TimeInterval) -> DispatchWallTime {
        DispatchWallTime.now() + seconds
    }

    nonisolated static func scheduleOnMain(after seconds: TimeInterval,
                                           execute item: DispatchWorkItem) {
        DispatchQueue.main.asyncAfter(wallDeadline: deadline(after: seconds), execute: item)
    }

    nonisolated static func schedule(after seconds: TimeInterval,
                                      on queue: DispatchQueue,
                                      execute item: DispatchWorkItem) {
        queue.asyncAfter(wallDeadline: deadline(after: seconds), execute: item)
    }
}
