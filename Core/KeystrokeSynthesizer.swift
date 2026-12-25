import AppKit
import CoreGraphics
import Foundation
import Synchronization

final class SequenceGate: Sendable {
    private let generation = Mutex<UInt64>(0)

    var current: UInt64 { generation.withLock { $0 } }

    func cancel() { generation.withLock { $0 &+= 1 } }

    func isCancelled(_ snapshot: UInt64) -> Bool { generation.withLock { $0 != snapshot } }
}

final class KeystrokeSynthesizer: @unchecked Sendable {
    private let sink: SyntheticEventSink

    private let shared: SharedModifierFlags

    private let sharedMouseButtons: SharedMouseButtons

    private var held = ModifierState()

    private var pressedKeyModifiers: [CGKeyCode: Action.Modifiers] = [:]

    private var heldMouseModifiers: [Action.MouseButton: Action.Modifiers] = [:]

    private var mouseButtons = MouseButtonState()

    private var clicks = ClickCounter()

    private let sequenceGate = SequenceGate()

    private var lastClickState: [Action.MouseButton: Int64] = [:]

    private let clickInterval: @Sendable () -> TimeInterval

    init(sink: SyntheticEventSink, shared: SharedModifierFlags,
         sharedMouseButtons: SharedMouseButtons = SharedMouseButtons(),
         clickInterval: @escaping @Sendable () -> TimeInterval = { NSEvent.doubleClickInterval }) {
        self.sink = sink
        self.shared = shared
        self.sharedMouseButtons = sharedMouseButtons
        self.clickInterval = clickInterval
    }

    func send(keyCode: CGKeyCode, modifiers: Action.Modifiers) {
        if Self.isModifier(keyCode: keyCode) {
            sendModifier(keyCode: keyCode, modifiers: modifiers)
            return
        }
        takeModifiers(modifiers)
        postKey(keyCode, down: true)
        sink.pause(Timings.keystrokeGap)
        postKey(keyCode, down: false)
        giveModifiers(modifiers)
    }

    private func sendModifier(keyCode: CGKeyCode, modifiers: Action.Modifiers) {
        let tookAny = takeModifiers(modifiers, pauseAfterLast: false)
        let posted = held.hold(keyCode: keyCode)
        if posted {
            if tookAny { sink.pause(Timings.modifierGap) }
            shared.publishOwn(held.flags)
            postKey(keyCode, down: true)
            sink.pause(Timings.keystrokeGap)
        }
        if held.release(keyCode: keyCode) {
            shared.publishOwn(held.flags)
            postKey(keyCode, down: false)
        }
        giveModifiers(modifiers)
    }

    var sequenceGeneration: UInt64 { sequenceGate.current }

    func cancelSequences() {
        sequenceGate.cancel()
    }

    func playSequence(_ steps: [Action.Step], generation: UInt64,
                      sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) {
        for (index, step) in steps.enumerated() {
            guard !sequenceGate.isCancelled(generation) else { return }
            if index > 0 { sleep(Timings.macroStepGap) }
            guard !sequenceGate.isCancelled(generation) else { return }
            send(keyCode: step.keyCode, modifiers: step.modifiers)
        }
    }

    func press(keyCode: CGKeyCode, modifiers: Action.Modifiers) {
        let taken = pressedKeyModifiers[keyCode] ?? []
        takeModifiers(modifiers.subtracting(taken))
        pressedKeyModifiers[keyCode] = taken.union(modifiers)
        postKey(keyCode, down: true)
    }

    func release(keyCode: CGKeyCode, modifiers: Action.Modifiers) {
        postKey(keyCode, down: false)
        if let taken = pressedKeyModifiers.removeValue(forKey: keyCode) {
            giveModifiers(taken)
        }
    }

    func pressForMacro(keyCode: CGKeyCode) {
        postKey(keyCode, down: true)
    }

    func releaseForMacro(keyCode: CGKeyCode) {
        postKey(keyCode, down: false)
    }

    func repeatKey(keyCode: CGKeyCode, modifiers: Action.Modifiers) {
        sink.postKey(keyCode, down: true, flags: eventFlags, autorepeat: true)
    }

    func holdModifier(keyCode: CGKeyCode) {
        guard held.hold(keyCode: keyCode) else { return }
        shared.publishOwn(held.flags)
        postKey(keyCode, down: true)
    }

    func releaseModifier(keyCode: CGKeyCode) {
        giveModifier(keyCode, pauseBefore: false)
    }

    func holdModifier(keyCode: CGKeyCode, extra: Action.Modifiers) {
        for code in ModifierState.keyCodes(for: extra) { holdModifier(keyCode: code) }
        holdModifier(keyCode: keyCode)
    }

    func releaseModifier(keyCode: CGKeyCode, extra: Action.Modifiers) {
        var postedAny = giveModifier(keyCode, pauseBefore: false)
        for code in ModifierState.keyCodes(for: extra).reversed() {
            if giveModifier(code, pauseBefore: postedAny) { postedAny = true }
        }
    }

    static func isModifier(keyCode: CGKeyCode) -> Bool {
        ModifierState.isModifier(keyCode: keyCode)
    }

    static let scrollLinesPerClick: Int32 = 3

    func scroll(direction: Int) {
        let natural = UserDefaults.standard.bool(forKey: "com.apple.swipescrolldirection")
        let sign: Int32 = natural ? 1 : -1
        let amount = Int32(direction > 0 ? 1 : -1) * Self.scrollLinesPerClick * sign
        sink.postScroll(lines: amount, flags: eventFlags)
    }

    func holdMouseButton(button: Action.MouseButton, modifiers: Action.Modifiers) {
        let isFirst = mouseButtons.hold(button)
        let taken = heldMouseModifiers[button] ?? []
        takeModifiers(modifiers.subtracting(taken), pauseAfterLast: isFirst)
        heldMouseModifiers[button] = taken.union(modifiers)
        guard isFirst else { return }

        let location = sink.mouseLocation
        let clickState = clicks.down(button: button,
                                     at: ProcessInfo.processInfo.systemUptime,
                                     location: location,
                                     interval: clickInterval(),
                                     slop: Timings.clickSeriesSlop)
        lastClickState[button] = clickState
        postMouse(button: button, type: button.eventTypes.down,
                  location: location, clickState: clickState)
        sharedMouseButtons.publish(mouseButtons.buttons)
    }

    func releaseMouseButton(button: Action.MouseButton, modifiers: Action.Modifiers) {
        guard mouseButtons.release(button) else { return }
        sharedMouseButtons.publish(mouseButtons.buttons)
        postMouse(button: button, type: button.eventTypes.up,
                  location: sink.mouseLocation, clickState: lastClickState[button] ?? 1)
        if let taken = heldMouseModifiers.removeValue(forKey: button) {
            giveModifiers(taken)
        }
    }

    func sendMouseClick(button: Action.MouseButton, modifiers: Action.Modifiers) {
        guard !mouseButtons.buttons.contains(button) else { return }
        let location = sink.mouseLocation
        let clickState = clicks.down(button: button,
                                     at: ProcessInfo.processInfo.systemUptime,
                                     location: location,
                                     interval: clickInterval(),
                                     slop: Timings.clickSeriesSlop)
        takeModifiers(modifiers)
        postMouse(button: button, type: button.eventTypes.down,
                  location: location, clickState: clickState)
        sink.pause(Timings.keystrokeGap)
        postMouse(button: button, type: button.eventTypes.up,
                  location: location, clickState: clickState)
        giveModifiers(modifiers)
    }

    func resetClickSeries() {
        clicks.reset()
        lastClickState.removeAll()
    }

    func releaseAllHeld() {
        let buttons = mouseButtons.buttons
        guard !held.isEmpty || !buttons.isEmpty else { return }

        mouseButtons.clear()
        sharedMouseButtons.publish([])

        var postedAny = false
        for button in [Action.MouseButton.left, .right, .center] where buttons.contains(button) {
            if postedAny { sink.pause(Timings.modifierGap) }
            postMouse(button: button, type: button.eventTypes.up,
                      location: sink.mouseLocation, clickState: lastClickState[button] ?? 1)
            postedAny = true
        }
        lastClickState.removeAll()
        heldMouseModifiers.removeAll()
        pressedKeyModifiers.removeAll()

        for (keyCode, own) in held.releaseAllPosted() {
            if postedAny { sink.pause(Timings.modifierGap) }
            shared.publishOwn(own)
            sink.postKey(keyCode, down: false,
                         flags: own.union(shared.foreign), autorepeat: false)
            postedAny = true
        }
    }

    private var eventFlags: CGEventFlags {
        held.flags.union(shared.foreign)
    }

    private func postKey(_ keyCode: CGKeyCode, down: Bool) {
        sink.postKey(keyCode, down: down, flags: eventFlags, autorepeat: false)
    }

    private func postMouse(button: Action.MouseButton, type: CGEventType,
                           location: CGPoint, clickState: Int64) {
        sink.postMouse(button, type: type, flags: eventFlags,
                       location: location, clickState: clickState)
    }

    @discardableResult
    private func takeModifiers(_ modifiers: Action.Modifiers, pauseAfterLast: Bool = true) -> Bool {
        let keyCodes = ModifierState.keyCodes(for: modifiers)
        let willPost = keyCodes.map { held.postedCode(for: $0) == nil }
        var postedAny = false
        for (index, keyCode) in keyCodes.enumerated() {
            guard held.hold(keyCode: keyCode) else { continue }
            shared.publishOwn(held.flags)
            postKey(keyCode, down: true)
            postedAny = true
            let hasFollowing = willPost[(index + 1)...].contains(true)
            if hasFollowing || pauseAfterLast {
                sink.pause(Timings.modifierGap)
            }
        }
        return postedAny
    }

    private func giveModifiers(_ modifiers: Action.Modifiers) {
        for keyCode in ModifierState.keyCodes(for: modifiers).reversed() {
            giveModifier(keyCode, pauseBefore: true)
        }
    }

    @discardableResult
    private func giveModifier(_ keyCode: CGKeyCode, pauseBefore: Bool) -> Bool {
        guard let posted = held.postedCode(for: keyCode),
              held.release(keyCode: keyCode) else { return false }
        shared.publishOwn(held.flags)
        if pauseBefore { sink.pause(Timings.modifierGap) }
        sink.postKey(posted, down: false, flags: eventFlags, autorepeat: false)
        return true
    }
}
