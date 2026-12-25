import CoreGraphics
import Foundation

enum MacroRecordingDelayMode: Codable, Equatable, Sendable {
    case recorded
    case fixed(ms: Int)
    case random(minMs: Int, maxMs: Int)
    case none
}

enum MacroRecordingInput: Equatable, Sendable {
    case keyDown(keyCode: CGKeyCode, isRepeat: Bool)
    case keyUp(keyCode: CGKeyCode)
    case modifier(keyCode: CGKeyCode, isDown: Bool)
    case capsLock
    case mouseDown(button: Action.MouseButton)
    case mouseUp(button: Action.MouseButton)
}

struct MacroRecordingSession: Equatable, Sendable {
    private let mode: MacroRecordingDelayMode
    private var heldKeys: Set<CGKeyCode> = []
    private var heldButtons: Set<Action.MouseButton> = []
    private var pressOrder: [Held] = []
    private var lastStepTimestamp: TimeInterval?

    private enum Held: Equatable, Sendable {
        case key(CGKeyCode)
        case button(Action.MouseButton)
    }

    private static let modifierKeyCodes: Set<CGKeyCode> =
        [54, 55, 56, 58, 59, 60, 61, 62]

    private static let capsLockKeyCode: CGKeyCode = 57

    init(mode: MacroRecordingDelayMode) {
        self.mode = mode
    }

    mutating func accept(_ input: MacroRecordingInput,
                         at timestamp: TimeInterval) -> [MacroStep] {
        switch input {
        case .keyDown(let keyCode, let isRepeat):
            guard !isRepeat, !heldKeys.contains(keyCode) else { return [] }
            heldKeys.insert(keyCode)
            pressOrder.append(.key(keyCode))
            return event(steps: [.keyDown(keyCode: keyCode)], at: timestamp)

        case .keyUp(let keyCode):
            guard heldKeys.remove(keyCode) != nil else { return [] }
            removeFromPressOrder(.key(keyCode))
            return event(steps: [.keyUp(keyCode: keyCode)], at: timestamp)

        case .modifier(let keyCode, let isDown):
            guard Self.modifierKeyCodes.contains(keyCode) else { return [] }
            if isDown {
                guard !heldKeys.contains(keyCode) else { return [] }
                heldKeys.insert(keyCode)
                pressOrder.append(.key(keyCode))
                return event(steps: [.keyDown(keyCode: keyCode)], at: timestamp)
            }
            guard heldKeys.remove(keyCode) != nil else { return [] }
            removeFromPressOrder(.key(keyCode))
            return event(steps: [.keyUp(keyCode: keyCode)], at: timestamp)

        case .capsLock:
            if heldKeys.remove(Self.capsLockKeyCode) != nil {
                removeFromPressOrder(.key(Self.capsLockKeyCode))
            }
            return event(steps: [.keyDown(keyCode: Self.capsLockKeyCode),
                                 .keyUp(keyCode: Self.capsLockKeyCode)],
                         at: timestamp)

        case .mouseDown(let button):
            guard !heldButtons.contains(button) else { return [] }
            heldButtons.insert(button)
            pressOrder.append(.button(button))
            return event(steps: [.mouseDown(button: button)], at: timestamp)

        case .mouseUp(let button):
            guard heldButtons.remove(button) != nil else { return [] }
            removeFromPressOrder(.button(button))
            return event(steps: [.mouseUp(button: button)], at: timestamp)
        }
    }

    mutating func finish() -> [MacroStep] {
        var steps: [MacroStep] = []
        for held in pressOrder.reversed() {
            switch held {
            case .key(let keyCode):
                steps.append(.keyUp(keyCode: keyCode))
            case .button(let button):
                steps.append(.mouseUp(button: button))
            }
        }
        heldKeys.removeAll()
        heldButtons.removeAll()
        pressOrder.removeAll()
        lastStepTimestamp = nil
        return steps
    }

    private mutating func removeFromPressOrder(_ held: Held) {
        if let index = pressOrder.lastIndex(of: held) {
            pressOrder.remove(at: index)
        }
    }

    private mutating func event(steps: [MacroStep],
                                at timestamp: TimeInterval) -> [MacroStep] {
        var result: [MacroStep] = []
        if let previous = lastStepTimestamp {
            result.append(contentsOf: delaySteps(for: timestamp - previous))
        }
        lastStepTimestamp = timestamp
        result.append(contentsOf: steps)
        return result
    }

    private func delaySteps(for interval: TimeInterval) -> [MacroStep] {
        switch mode {
        case .recorded:
            let ms = Self.clampedMilliseconds(interval)
            return ms > 0 ? [.delay(ms: ms)] : []
        case .fixed(let ms):
            let value = Self.clamped(ms)
            return value > 0 ? [.delay(ms: value)] : []
        case .random(let minMs, let maxMs):
            var low = Self.clamped(minMs)
            var high = Self.clamped(maxMs)
            if low > high { swap(&low, &high) }
            return high > 0 ? [.randomDelay(minMs: low, maxMs: high)] : []
        case .none:
            return []
        }
    }

    private static func clamped(_ ms: Int) -> Int {
        min(max(ms, 0), Timings.macroMaxDelayMs)
    }

    private static func clampedMilliseconds(_ interval: TimeInterval) -> Int {
        let raw = (interval * 1000).rounded()
        guard raw.isFinite else { return 0 }
        return clamped(Int(min(max(raw, 0), Double(Timings.macroMaxDelayMs))))
    }
}
