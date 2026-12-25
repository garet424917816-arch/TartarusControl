import CoreGraphics
import Foundation

struct MouseButtonState: Equatable {
    private(set) var buttons: Set<Action.MouseButton> = []

    private var counts: [Action.MouseButton: Int] = [:]

    init() {}

    @discardableResult
    mutating func hold(_ button: Action.MouseButton) -> Bool {
        let count = counts[button, default: 0]
        counts[button] = count + 1
        guard count == 0 else { return false }
        buttons.insert(button)
        return true
    }

    @discardableResult
    mutating func release(_ button: Action.MouseButton) -> Bool {
        guard let count = counts[button], count > 0 else { return false }
        guard count == 1 else {
            counts[button] = count - 1
            return false
        }
        counts.removeValue(forKey: button)
        buttons.remove(button)
        return true
    }

    mutating func clear() {
        buttons = []
        counts = [:]
    }
}

enum MouseButtonMask {
    static func pressed(previous: UInt8, current: UInt8) -> UInt8 {
        current & ~previous
    }

    static func released(previous: UInt8, current: UInt8) -> UInt8 {
        previous & ~current
    }
}

struct ClickCounter: Equatable {
    private var button: Action.MouseButton?
    private var time: TimeInterval = 0
    private var location: CGPoint = .zero
    private var count: Int64 = 0

    init() {}

    mutating func reset() {
        self = ClickCounter()
    }

    mutating func down(button: Action.MouseButton, at time: TimeInterval,
                       location: CGPoint, interval: TimeInterval, slop: CGFloat) -> Int64 {
        let dx = location.x - self.location.x
        let dy = location.y - self.location.y
        let moved = (dx * dx + dy * dy).squareRoot()

        let elapsed = time - self.time
        let continues = self.button == button
            && elapsed >= 0
            && elapsed <= interval
            && moved <= slop

        self.button = button
        self.time = time
        self.location = location
        count = continues ? count + 1 : 1
        return count
    }
}
