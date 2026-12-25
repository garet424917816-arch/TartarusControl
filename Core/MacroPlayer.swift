import CoreGraphics
import Foundation
import Synchronization

final class MacroPlayer: @unchecked Sendable {
    private enum Held: Equatable {
        case key(CGKeyCode)
        case modifier(CGKeyCode)
        case mouse(Action.MouseButton)
    }

    private final class Run: @unchecked Sendable {
        let id: UInt64
        let source: HoldSource
        let steps: [MacroStep]
        let laps: Int?

        var cancelled = false
        var pending: DispatchWorkItem?

        var index = 0
        var lap = 0
        var held: [Held] = []
        var loggedCapsLock = false

        init(id: UInt64, source: HoldSource, steps: [MacroStep], laps: Int?) {
            self.id = id
            self.source = source
            self.steps = steps
            self.laps = laps
        }

        var exhausted: Bool { laps.map { lap >= $0 } ?? false }
    }

    private struct State {
        var runs: [HoldSource: Run] = [:]
        var nextId: UInt64 = 0
    }

    private let synthesizer: KeystrokeSynthesizer
    private let queue: DispatchQueue
    private let random: @Sendable (ClosedRange<Int>) -> Int
    private let log: @Sendable (String) -> Void
    private let onFinished: @Sendable (HoldSource) -> Void
    private let state = Mutex(State())

    init(synthesizer: KeystrokeSynthesizer,
         queue: DispatchQueue,
         random: @escaping @Sendable (ClosedRange<Int>) -> Int = { Int.random(in: $0) },
         log: @escaping @Sendable (String) -> Void = { _ in },
         onFinished: @escaping @Sendable (HoldSource) -> Void = { _ in }) {
        self.synthesizer = synthesizer
        self.queue = queue
        self.random = random
        self.log = log
        self.onFinished = onFinished
    }

    func start(_ macro: Macro, playback: Action.Playback, source: HoldSource) {
        let laps: Int?
        switch playback {
        case .once: laps = 1
        case .times(let count): laps = max(count, 0)
        case .whileHeld, .toggle: laps = nil
        }
        guard !macro.steps.isEmpty, laps != 0 else {
            if !isRunning(source) { queue.async { [onFinished] in onFinished(source) } }
            return
        }
        let run = state.withLock { state -> Run? in
            guard state.runs[source] == nil else { return nil }
            state.nextId += 1
            let run = Run(id: state.nextId, source: source, steps: macro.steps, laps: laps)
            state.runs[source] = run
            return run
        }
        guard let run else { return }
        queue.async { [self] in step(run) }
    }

    func stop(source: HoldSource) {
        let run = state.withLock { state -> Run? in
            guard let run = state.runs.removeValue(forKey: source) else { return nil }
            Self.cancel(run)
            return run
        }
        guard let run else { return }
        queue.async { [self] in releaseHeld(of: run) }
    }

    func stopAll(except: HoldSource? = nil) {
        let victims = state.withLock { state -> [Run] in
            let victims = state.runs.values.filter { $0.source != except }
                .sorted { $0.id > $1.id }
            for run in victims {
                state.runs[run.source] = nil
                Self.cancel(run)
            }
            return victims
        }
        guard !victims.isEmpty else { return }
        queue.async { [self] in for run in victims { releaseHeld(of: run) } }
    }

    func isRunning(_ source: HoldSource) -> Bool {
        state.withLock { $0.runs[source] != nil }
    }

    func runForLifetimeProbe(_ source: HoldSource) -> AnyObject? {
        state.withLock { $0.runs[source] }
    }

    func runningSources(except: HoldSource? = nil) -> [HoldSource] {
        state.withLock { $0.runs.keys.filter { $0 != except } }
    }

    private static func cancel(_ run: Run) {
        run.cancelled = true
        run.pending?.cancel()
        run.pending = nil
    }

    private func isCancelled(_ run: Run) -> Bool {
        state.withLock { _ in run.cancelled }
    }

    private static func isPause(_ step: MacroStep) -> Bool {
        switch step {
        case .delay, .randomDelay: return true
        case .keyDown, .keyUp, .mouseDown, .mouseUp: return false
        }
    }

    private static func clamp(_ ms: Int) -> Int { min(max(ms, 0), Timings.macroMaxDelayMs) }

    private func step(_ run: Run) {
        while !isCancelled(run) {
            if run.exhausted { finish(run); return }
            let step = run.steps[run.index]
            run.index += 1
            if run.index == run.steps.count {
                run.index = 0
                run.lap += 1
            }
            switch step {
            case .delay(let ms):
                schedule(run, afterMs: ms)
                return
            case .randomDelay(let minMs, let maxMs):
                let low = Self.clamp(min(minMs, maxMs))
                let high = Self.clamp(max(minMs, maxMs))
                schedule(run, afterMs: random(low...high))
                return
            case .keyDown, .keyUp, .mouseDown, .mouseUp:
                perform(step, in: run)
                if run.exhausted || Self.isPause(run.steps[run.index]) { continue }
                schedule(run, after: Timings.macroStepGap)
                return
            }
        }
    }

    private func schedule(_ run: Run, afterMs ms: Int) {
        schedule(run, after: TimeInterval(Self.clamp(ms)) / 1000)
    }

    private func schedule(_ run: Run, after seconds: TimeInterval) {
        let item = DispatchWorkItem { [self] in step(run) }
        let accepted = state.withLock { _ -> Bool in
            guard !run.cancelled else { return false }
            run.pending = item
            return true
        }
        guard accepted else { return }
        queue.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func finish(_ run: Run) {
        releaseHeld(of: run)
        let natural = state.withLock { state -> Bool in
            guard !run.cancelled, state.runs[run.source] === run else { return false }
            run.pending = nil
            state.runs[run.source] = nil
            return true
        }
        if natural { onFinished(run.source) }
    }

    private func perform(_ step: MacroStep, in run: Run) {
        switch step {
        case .keyDown(let keyCode):
            guard playable(keyCode, in: run) else { return }
            if ModifierState.isModifier(keyCode: keyCode) {
                synthesizer.holdModifier(keyCode: keyCode)
                run.held.append(.modifier(keyCode))
            } else {
                synthesizer.pressForMacro(keyCode: keyCode)
                run.held.append(.key(keyCode))
            }
        case .keyUp(let keyCode):
            guard playable(keyCode, in: run) else { return }
            unhold(ModifierState.isModifier(keyCode: keyCode) ? .modifier(keyCode) : .key(keyCode),
                   in: run)
        case .mouseDown(let button):
            synthesizer.holdMouseButton(button: button, modifiers: [])
            run.held.append(.mouse(button))
        case .mouseUp(let button):
            unhold(.mouse(button), in: run)
        case .delay, .randomDelay:
            break
        }
    }

    private func playable(_ keyCode: CGKeyCode, in run: Run) -> Bool {
        guard keyCode == HoldTracker.capsLockKeyCode else { return true }
        if !run.loggedCapsLock {
            run.loggedCapsLock = true
            log("макрос: кроки CapsLock (0x39) пропущено - у нього немає keyUp")
        }
        return false
    }

    private func unhold(_ held: Held, in run: Run) {
        guard let index = run.held.lastIndex(of: held) else { return }
        run.held.remove(at: index)
        release(held)
    }

    private func releaseHeld(of run: Run) {
        for held in run.held.reversed() { release(held) }
        run.held.removeAll()
    }

    private func release(_ held: Held) {
        switch held {
        case .key(let keyCode): synthesizer.releaseForMacro(keyCode: keyCode)
        case .modifier(let keyCode): synthesizer.releaseModifier(keyCode: keyCode)
        case .mouse(let button): synthesizer.releaseMouseButton(button: button, modifiers: [])
        }
    }
}
