import CoreGraphics
import Foundation
import Synchronization

protocol SyntheticEventSink: AnyObject {
    func postKey(_ keyCode: CGKeyCode, down: Bool, flags: CGEventFlags, autorepeat: Bool)
    func postMouse(_ button: Action.MouseButton, type: CGEventType, flags: CGEventFlags,
                   location: CGPoint, clickState: Int64)
    func postScroll(lines: Int32, flags: CGEventFlags)
    func pause(_ interval: TimeInterval)
    var mouseLocation: CGPoint { get }
}

enum SyntheticEventMarker {
    static let userData: Int64 = 0x5453_3301
}

final class SharedModifierFlags: Sendable {
    static let modifiersMask: CGEventFlags = [
        .maskShift, .maskControl, .maskAlternate, .maskCommand,
    ]

    private static let deviceDependentBits: [(modifier: CGEventFlags, bits: UInt64)] = [
        (.maskControl, 0x0000_0001 | 0x0000_2000),
        (.maskShift, 0x0000_0002 | 0x0000_0004),
        (.maskCommand, 0x0000_0008 | 0x0000_0010),
        (.maskAlternate, 0x0000_0020 | 0x0000_0040),
    ]

    private struct State: Sendable {
        var own: UInt64 = 0
        var foreign: UInt64 = 0
        var device: UInt64 = 0
    }

    private let state = Mutex(State())

    init() {}

    var own: CGEventFlags {
        CGEventFlags(rawValue: state.withLock { $0.own })
    }

    func publishOwn(_ flags: CGEventFlags) {
        state.withLock { $0.own = flags.rawValue }
    }

    var foreign: CGEventFlags {
        CGEventFlags(rawValue: state.withLock { $0.foreign })
    }

    var device: CGEventFlags {
        CGEventFlags(rawValue: state.withLock { $0.device })
    }

    func recordDevice(flag: CGEventFlags, raw: CGEventFlags) {
        guard let bit = Self.singleMaskBit(flag) else { return }
        state.withLock { state in
            let pressed = state.device & bit.rawValue == 0
                && raw.rawValue & bit.rawValue != 0
            if pressed {
                state.device |= bit.rawValue
            } else {
                state.device &= ~bit.rawValue
            }
            let masked = raw.rawValue & Self.modifiersMask.rawValue
            state.foreign &= masked & ~state.device
        }
    }

    private static func singleMaskBit(_ flag: CGEventFlags) -> CGEventFlags? {
        let bits = flag.rawValue & modifiersMask.rawValue
        guard bits != 0, bits & (bits &- 1) == 0, flag.rawValue == bits else { return nil }
        return CGEventFlags(rawValue: bits)
    }

    func clearForeign() {
        state.withLock { $0.foreign = 0 }
    }

    func recordForeign(raw: CGEventFlags) {
        state.withLock { state in
            let masked = raw.rawValue & Self.modifiersMask.rawValue
            state.foreign = masked & ~state.own & ~state.device
        }
    }

    func recordForeignModifierChange(raw: CGEventFlags) {
        state.withLock { state in
            let masked = raw.rawValue & Self.modifiersMask.rawValue
            state.device &= masked
            state.foreign = masked & ~state.own & ~state.device
        }
    }

    func passThroughFlags(raw: CGEventFlags) -> CGEventFlags {
        state.withLock { state in
            let device = CGEventFlags(rawValue: state.device)
            var flags = raw
            flags.subtract(device.intersection(Self.modifiersMask))
            for entry in Self.deviceDependentBits where device.contains(entry.modifier) {
                flags.subtract(CGEventFlags(rawValue: entry.bits))
            }
            flags.insert(CGEventFlags(rawValue: state.own))
            return flags
        }
    }

    func restoreDevice(_ flags: CGEventFlags) {
        state.withLock { state in
            state.device = flags.rawValue & Self.modifiersMask.rawValue
            state.foreign &= ~state.device
        }
    }

    func clearDevice() {
        state.withLock { $0.device = 0 }
    }
}

final class SharedMouseButtons: Sendable {
    private let state = Mutex<Set<Action.MouseButton>>([])

    init() {}

    var held: Set<Action.MouseButton> {
        state.withLock { $0 }
    }

    func publish(_ buttons: Set<Action.MouseButton>) {
        state.withLock { $0 = buttons }
    }
}

final class CGEventSink: SyntheticEventSink, @unchecked Sendable {
    private let source: CGEventSource?

    init() {
        source = CGEventSource(stateID: .privateState)
    }

    func postKey(_ keyCode: CGKeyCode, down: Bool, flags: CGEventFlags, autorepeat: Bool) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else {
            return
        }
        event.flags = flags
        if autorepeat {
            event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        }
        mark(event)
        event.post(tap: .cghidEventTap)
    }

    func postMouse(_ button: Action.MouseButton, type: CGEventType, flags: CGEventFlags,
                   location: CGPoint, clickState: Int64) {
        guard let event = CGEvent(mouseEventSource: source,
                                  mouseType: type,
                                  mouseCursorPosition: location,
                                  mouseButton: Self.cgButton(for: button)) else {
            return
        }
        event.flags = flags
        event.setIntegerValueField(.mouseEventClickState, value: clickState)
        mark(event)
        event.post(tap: .cghidEventTap)
    }

    func postScroll(lines: Int32, flags: CGEventFlags) {
        guard let event = CGEvent(scrollWheelEvent2Source: source,
                                  units: .line,
                                  wheelCount: 1,
                                  wheel1: lines, wheel2: 0, wheel3: 0) else {
            return
        }
        event.flags = flags
        mark(event)
        event.post(tap: .cghidEventTap)
    }

    func pause(_ interval: TimeInterval) {
        Thread.sleep(forTimeInterval: interval)
    }

    var mouseLocation: CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private func mark(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
    }

    private static func cgButton(for button: Action.MouseButton) -> CGMouseButton {
        switch button {
        case .left: return .left
        case .right: return .right
        case .center: return .center
        }
    }
}
