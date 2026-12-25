import AppKit
import CoreGraphics
import Foundation

enum LightingPolicyOutput: Equatable, Sendable {
    case profileEffect
    case off
}

struct LightingPolicyState: Equatable, Sendable {
    enum Input: Equatable, Sendable {
        case displayOff
        case displayOn
        case idle(seconds: TimeInterval)
        case inputAfterDisplayOff
        case sleep
        case wake
        case settings(LightingPolicySettings)
    }

    fileprivate var displayIsOff = false
    fileprivate var isIdle = false
    fileprivate var isAsleep = false
    fileprivate var settings: LightingPolicySettings

    private(set) var output: LightingPolicyOutput

    init(settings: LightingPolicySettings) {
        self.settings = settings
        self.output = Self.computedOutput(settings: settings,
                                          displayIsOff: false,
                                          isIdle: false,
                                          isAsleep: false)
    }

    mutating func handle(_ input: Input) -> LightingPolicyOutput? {
        switch input {
        case .displayOff:
            displayIsOff = true
        case .displayOn:
            displayIsOff = false
            if isAsleep {
                isAsleep = false
            }
        case .idle(let seconds):
            isIdle = seconds >= Double(settings.idleMinutes) * 60
        case .inputAfterDisplayOff:
            if !isAsleep {
                displayIsOff = false
            }
        case .sleep:
            isAsleep = true
        case .wake:
            isAsleep = false
        case .settings(let newSettings):
            settings = newSettings
        }

        let newOutput = Self.computedOutput(settings: settings,
                                            displayIsOff: displayIsOff,
                                            isIdle: isIdle,
                                            isAsleep: isAsleep)
        guard newOutput != output else { return nil }
        output = newOutput
        return newOutput
    }

    private static func computedOutput(settings: LightingPolicySettings,
                                       displayIsOff: Bool,
                                       isIdle: Bool,
                                       isAsleep: Bool) -> LightingPolicyOutput {
        if isAsleep { return .off }
        if settings.offWhenDisplayOff && displayIsOff { return .off }
        if settings.offWhenIdle && isIdle { return .off }
        return .profileEffect
    }
}

@MainActor
final class LightingPolicy {
    private let onChange: @MainActor (LightingPolicyOutput, String) -> Void

    private var state: LightingPolicyState
    private var idleTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var displayOffUptime: TimeInterval?

    private let notificationCenter: NotificationCenter

    private let idleSeconds: @MainActor () -> TimeInterval

    private let uptime: @MainActor () -> TimeInterval

    private let idlePollInterval: TimeInterval

    var output: LightingPolicyOutput { state.output }

    init(settings: LightingPolicySettings,
         notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
         idleSeconds: @escaping @MainActor () -> TimeInterval = LightingPolicy.systemIdleSeconds,
         uptime: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         idlePollInterval: TimeInterval = Timings.idlePollInterval,
         onChange: @escaping @MainActor (LightingPolicyOutput, String) -> Void) {
        self.state = LightingPolicyState(settings: settings)
        self.notificationCenter = notificationCenter
        self.idleSeconds = idleSeconds
        self.uptime = uptime
        self.idlePollInterval = idlePollInterval
        self.onChange = onChange
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification,
                               object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.deliverDisplayOff() }
            },
            center.addObserver(forName: NSWorkspace.screensDidWakeNotification,
                               object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.deliverDisplayOn() }
            },
            center.addObserver(forName: NSWorkspace.willSleepNotification,
                               object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.deliver(.sleep, reason: "сон") }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification,
                               object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.deliver(.wake, reason: "пробудження") }
            },
        ]
        syncIdleTimer()
        deliverFreshIdle()
    }

    func update(settings: LightingPolicySettings) {
        syncIdleTimer()
        deliverFreshIdle()
        deliver(.settings(settings), reason: "налаштування")
        deliverFreshIdle()
    }

    func stop() {
        let center = notificationCenter
        for observer in observers {
            center.removeObserver(observer)
        }
        observers.removeAll()
        idleTimer?.invalidate()
        idleTimer = nil
    }

    private func deliver(_ input: LightingPolicyState.Input, reason: String) {
        guard let newOutput = state.handle(input) else { return }
        onChange(newOutput, reason)
    }

    private func deliverDisplayOff() {
        displayOffUptime = uptime()
        deliver(.displayOff, reason: "дисплей вимкнено")
    }

    private func deliverDisplayOn() {
        let reason = state.isAsleep ? "дисплей увімкнено, сон закрито" : "дисплей увімкнено"
        deliver(.displayOn, reason: reason)
    }

    private func deliverIdle(seconds: TimeInterval) {
        let wasIdle = state.isIdle
        guard let newOutput = state.handle(.idle(seconds: seconds)) else { return }
        let reason = wasIdle && !state.isIdle
            ? "простій закінчився"
            : "простій \(state.settings.idleMinutes) хв"
        onChange(newOutput, reason)
    }

    private func deliverFreshIdle() {
        guard idleTimer != nil else { return }
        let seconds = idleSeconds()
        deliverIdle(seconds: seconds)
        if state.displayIsOff, !state.isAsleep, isInputAfterDisplayOff(seconds: seconds) {
            deliver(.inputAfterDisplayOff, reason: "ввід при вимкненому дисплеї")
        }
    }

    private func isInputAfterDisplayOff(seconds: TimeInterval) -> Bool {
        guard let displayOffUptime else { return false }
        return seconds < uptime()
            - displayOffUptime - Timings.displayOffInputGrace
    }

    private func syncIdleTimer() {
        guard !observers.isEmpty, idleTimer == nil else { return }
        idleTimer = makeIdleTimer(interval: idlePollInterval)
    }

    private nonisolated func makeIdleTimer(interval: TimeInterval) -> Timer {
        CommonModeTimer.scheduleOnMain(interval: interval) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.deliverFreshIdle()
            }
        }
    }

    static func systemIdleSeconds() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(
            .combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
}
