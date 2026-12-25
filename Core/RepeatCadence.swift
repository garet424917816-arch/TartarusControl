import Foundation

struct RepeatCadence {
    private static let doubleNanos =
        UInt64((Timings.repeatCadenceDouble * 1_000_000_000).rounded())
    private static let pauseNanos =
        UInt64((Timings.repeatCadencePause * 1_000_000_000).rounded())
    private static let slowPostNanos =
        UInt64((Timings.repeatCadenceSlowPost * 1_000_000_000).rounded())

    private let keyCode: UInt16
    private var ticks = 0
    private var lastFire: UInt64?
    private var intervals: [UInt64] = []
    private var slowPosts = 0
    private var maxPost: UInt64 = 0

    init(keyCode: UInt16) {
        self.keyCode = keyCode
    }

    mutating func record(fireAt: UInt64, postNanos: UInt64) {
        ticks += 1
        if let lastFire, fireAt >= lastFire {
            intervals.append(fireAt - lastFire)
        }
        lastFire = fireAt
        if postNanos > Self.slowPostNanos {
            slowPosts += 1
        }
        maxPost = max(maxPost, postNanos)
    }

    var summaryLine: String? {
        guard ticks >= 2 else { return nil }
        let sorted = intervals.sorted()
        let median = sorted.isEmpty ? 0 : sorted[(sorted.count - 1) / 2]
        let doubles = intervals.filter { $0 < Self.doubleNanos }.count
        let pauses = intervals.filter { $0 > Self.pauseNanos }.count
        let maxInterval = sorted.last ?? 0
        return "повтор kc=\(keyCode): тиків \(ticks), мед \(Self.milliseconds(median)) мс, "
            + "подвійних \(doubles), пауз \(pauses), макс \(Self.milliseconds(maxInterval)) мс; "
            + "постинг>\(Self.milliseconds(Self.slowPostNanos)) мс \(slowPosts), "
            + "постинг макс \(Self.milliseconds(maxPost)) мс"
    }

    private static func milliseconds(_ nanos: UInt64) -> Int {
        Int((nanos + 500_000) / 1_000_000)
    }
}
