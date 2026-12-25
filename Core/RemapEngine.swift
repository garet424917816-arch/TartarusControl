import AppKit
@preconcurrency import CoreGraphics
import Foundation

struct EngineStatus: Sendable, Equatable {
    var suppressedCount = 0
    var lastActionDescription: String?
    var physicalKeyMonitorFailed = false
    var lastError: String?
    var wheelSeized = false
    var wheelError: String?
    var isRunning = false
}

struct EngineDeviceMap: Sendable {
    let vendorID: Int
    let productID: Int
    let byKeyCode: [CGKeyCode: DeviceMap.Key]
    let byWheelDirection: [Int: DeviceMap.Key]
    let byMouseButtonMask: [UInt8: DeviceMap.Key]
    let keysByName: [String: DeviceMap.Key]

    init(_ map: DeviceMap) {
        vendorID = map.device.vendorId
        productID = map.device.productId
        byKeyCode = map.byKeyCode
        byWheelDirection = map.byWheelDirection
        byMouseButtonMask = map.byMouseButtonMask
        keysByName = Dictionary(map.keys.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

@EngineActor
final class RemapEngine {
    private(set) var isRunning = false
    private(set) var lastError: String?
    private(set) var suppressedCount = 0
    private(set) var lastActionDescription: String?

    private(set) var physicalKeyMonitorFailed = false

    private let identity: DeviceIdentity

    private let physicalKeyMonitor: PhysicalKeyMonitor

    private nonisolated let sharedModifierFlags: SharedModifierFlags
    private nonisolated let sharedMouseButtons: SharedMouseButtons
    private nonisolated let synthesizer: KeystrokeSynthesizer

    private let keysByCode: [CGKeyCode: DeviceMap.Key]
    private let keysByWheelDirection: [Int: DeviceMap.Key]

    private let keysByName: [String: DeviceMap.Key]

    private let keyPresses: KeyPressRelay

    private var tracker: HoldTracker

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var healthTimer: Timer?

    #if DEBUG
    private var debugTapDisableTimer: Timer?
    private var debugTapRecoveryNotBefore: TimeInterval?
    #endif

    private let permissionsGranted: () -> Bool

    private var recovery = TapRecoveryPolicy()

    private var tearDownScheduled = false

    var onTapTearDown: (@MainActor @Sendable (TapRecoveryPolicy.TearDownReason) -> Void)?

    var onProfileSwitch: (@MainActor @Sendable (UUID) -> Void)?

    var onStatus: (@MainActor @Sendable (EngineStatus) -> Void)?
    private let seizer: MouseInterfaceSeizer
    private var lastDeliveredStatus: EngineStatus?
    private var statusThrottle = EngineStatusThrottle(interval: Timings.engineStatusInterval)
    private var statusTimer: Timer?

    private static let threadStartLog: Void = DiagnosticLog.write("потік движка запущено", to: .engine)

    private nonisolated let synthesisQueue = DispatchQueue(
        label: "photo.redkov.TartarusControl.synthesis",
        qos: .userInteractive
    )

    private nonisolated(unsafe) var repeatTimings = Timings.KeyRepeat.read()

    private var macros: [UUID: Macro] = [:]
    private var macroLibrary: [Macro] = []
    private var macroInterruption = MacroInterruption.default

    private lazy var macroPlayer = makeMacroPlayer()

    private nonisolated func makeMacroPlayer() -> MacroPlayer {
        MacroPlayer(synthesizer: synthesizer, queue: synthesisQueue,
                    log: { DiagnosticLog.write($0, to: .engine) },
                    onFinished: { [weak self] source in
            EngineActor.enqueue { [weak self] in
                guard let self, !self.macroPlayer.isRunning(source) else { return }
                self.macroFinished(source)
            }
        })
    }

    init(map: EngineDeviceMap,
         bindings: [String: Action],
         hypershiftLayer: [String: Action] = [:],
         keyPresses: KeyPressRelay = KeyPressRelay(),
         permissionsGranted: @escaping () -> Bool = { Permissions.currentStatus().allGranted }) throws {
        _ = Self.threadStartLog
        self.keyPresses = keyPresses
        let shared = SharedModifierFlags()
        self.sharedModifierFlags = shared
        let sharedMouseButtons = SharedMouseButtons()
        self.sharedMouseButtons = sharedMouseButtons
        self.synthesizer = KeystrokeSynthesizer(sink: CGEventSink(), shared: shared,
                                                sharedMouseButtons: sharedMouseButtons)

        self.tracker = HoldTracker(bindings: bindings, hypershiftLayer: hypershiftLayer)
        self.permissionsGranted = permissionsGranted
        self.keysByCode = map.byKeyCode
        self.keysByWheelDirection = map.byWheelDirection
        self.keysByName = map.keysByName
        self.identity = try DeviceIdentity(vendorID: map.vendorID,
                                           productID: map.productID)
        self.physicalKeyMonitor = PhysicalKeyMonitor(vendorID: map.vendorID,
                                                     productID: map.productID)
        self.seizer = MouseInterfaceSeizer(vendorID: map.vendorID,
                                            productID: map.productID)
        seizer.onWheel = { [weak self] direction in
            self?.performBinding(named: direction > 0 ? "wheel-up" : "wheel-down",
                                 wheelDirection: direction)
        }
        seizer.onButton = { [weak self] mask, isDown in
            guard let key = map.byMouseButtonMask[mask] else { return }
            if isDown { self?.pressButton(named: key.name) }
            else { self?.releaseButton(named: key.name) }
        }
    }

    var status: EngineStatus {
        EngineStatus(suppressedCount: suppressedCount, lastActionDescription: lastActionDescription,
                     physicalKeyMonitorFailed: physicalKeyMonitorFailed, lastError: lastError,
                     wheelSeized: seizer.isSeized, wheelError: seizer.lastError, isRunning: isRunning)
    }

    func deviceDisconnected() {
        deviceTopologyChanged()
        seizer.stop()
        publishStatus()
    }

    func deviceReconnected() -> EngineStatus {
        deviceTopologyChanged()
        if isRunning {
            seizer.stop()
            seizer.start()
            if let error = seizer.lastError { log("колесо після перепідключення: \(error)") }
        }
        publishStatus()
        return status
    }

    private func publishStatus() {
        let snapshot = status
        guard snapshot != lastDeliveredStatus else { return }
        let urgent = lastDeliveredStatus.map {
            $0.physicalKeyMonitorFailed != snapshot.physicalKeyMonitorFailed
                || $0.lastError != snapshot.lastError || $0.wheelSeized != snapshot.wheelSeized
                || $0.wheelError != snapshot.wheelError || $0.isRunning != snapshot.isRunning
        } ?? true
        switch statusThrottle.submit(now: Self.monotonicNow(), urgent: urgent) {
        case .deliverNow:
            statusTimer?.invalidate()
            statusTimer = nil
            deliverStatus(snapshot)
        case .schedule(let deadline):
            statusTimer = makeStatusTimer(after: max(0, deadline - Self.monotonicNow()))
        case .none: break
        }
    }

    private func deliverStatus(_ snapshot: EngineStatus) {
        guard snapshot != lastDeliveredStatus else { return }
        lastDeliveredStatus = snapshot
        sendStatus(snapshot, callback: onStatus)
    }

    private nonisolated func makeStatusTimer(after delay: TimeInterval) -> Timer {
        CommonModeTimer.scheduleOnCurrent(interval: delay, repeats: false) { [weak self] _ in
            EngineActor.assumeIsolated {
                guard let self else { return }
                self.statusTimer = nil
                if self.statusThrottle.fire(now: Self.monotonicNow()) {
                    self.deliverStatus(self.status)
                }
            }
        }
    }

    private nonisolated func sendStatus(_ snapshot: EngineStatus,
        callback: (@MainActor @Sendable (EngineStatus) -> Void)?) {
        DispatchQueue.main.async { callback?(snapshot) }
    }

    private nonisolated func notifyTapTearDown(_ reason: TapRecoveryPolicy.TearDownReason,
        callback: (@MainActor @Sendable (TapRecoveryPolicy.TearDownReason) -> Void)?) {
        DispatchQueue.main.async { callback?(reason) }
    }

    private nonisolated func requestProfileSwitch(_ id: UUID,
        callback: (@MainActor @Sendable (UUID) -> Void)?) {
        DispatchQueue.main.async { callback?(id) }
    }

    private nonisolated func launchApp(_ bundleId: String) {
        DispatchQueue.main.async {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else { return }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private nonisolated static func tapCallback() -> CGEventTapCallBack {
        { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let engine = Unmanaged<RemapEngine>.fromOpaque(context).takeUnretainedValue()
            return engine.handle(type: type, event: event)
        }
    }

    private nonisolated func postPress(_ payload: HoldPayload, modifiers: Action.Modifiers,
                                       isModifier: Bool) {
        synthesisQueue.async { [synthesizer] in
            switch payload {
            case .key(let keyCode):
                if isModifier { synthesizer.holdModifier(keyCode: keyCode, extra: modifiers) }
                else { synthesizer.press(keyCode: keyCode, modifiers: modifiers) }
            case .mouseButton(let button):
                synthesizer.holdMouseButton(button: button, modifiers: modifiers)
            }
        }
    }

    private nonisolated func postSequence(_ steps: [Action.Step], generation: UInt64) {
        synthesisQueue.async { [synthesizer] in synthesizer.playSequence(steps, generation: generation) }
    }

    private nonisolated func postKeystroke(_ keyCode: CGKeyCode, modifiers: Action.Modifiers) {
        synthesisQueue.async { [synthesizer] in synthesizer.send(keyCode: keyCode, modifiers: modifiers) }
    }

    private nonisolated func postMouseClick(_ button: Action.MouseButton, modifiers: Action.Modifiers) {
        synthesisQueue.async { [synthesizer] in synthesizer.sendMouseClick(button: button, modifiers: modifiers) }
    }

    private nonisolated func postScroll(_ direction: Int) {
        synthesisQueue.async { [synthesizer] in synthesizer.scroll(direction: direction) }
    }

    private nonisolated func drainSynthesisQueue() {
        synthesisQueue.sync {}
    }

    private nonisolated func resetClickSeries() {
        synthesisQueue.async { [synthesizer] in synthesizer.resetClickSeries() }
    }

    func start() {
        guard !isRunning else { return }
        defer { publishStatus() }

        var mask: CGEventMask = 0
        for type in Self.watchedTypes {
            mask |= CGEventMask(1) << CGEventMask(type.rawValue)
        }

        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.tapCallback(),
            userInfo: context
        ) else {
            lastError = String(localized: "Could not create the event tap. Most likely the Accessibility permission is missing.")
            return
        }

        physicalKeyMonitor.start()
        physicalKeyMonitorFailed = physicalKeyMonitor.openFailed
        refreshDeviceFromMonitor()
        self.tap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(EngineActor.runLoop, runLoopSource, .commonModes)

        if let error = identity.startSourceWatching() { log(error) }
        identity.warmCache()
        CGEvent.tapEnable(tap: tap, enable: true)

        logStartupModifierState()

        startHealthTimer()
        isRunning = true
        lastError = nil
        seizer.start()
        if let error = seizer.lastError { log("колесо: \(error)") }
    }

    private func logStartupModifierState() {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        var names: [String] = []
        if flags.contains(.maskShift) { names.append("Shift") }
        if flags.contains(.maskControl) { names.append("Control") }
        if flags.contains(.maskAlternate) { names.append("Option") }
        if flags.contains(.maskCommand) { names.append("Command") }
        guard !names.isEmpty else { return }
        log("старт: у combinedSessionState вже стоять модифікатори"
            + " \(names.joined(separator: ", ")); движок їх не чіпає")
    }

    func stop() {
        seizer.stop()
        defer { publishStatus() }
        guard isRunning else { return }

        physicalKeyMonitor.stop()
        identity.stopSourceWatching()
        physicalKeyMonitorFailed = false
        healthTimer?.invalidate()
        healthTimer = nil

        #if DEBUG
        cancelTapDisableForTesting()
        #endif

        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource {
            CFRunLoopRemoveSource(EngineActor.runLoop, runLoopSource, .commonModes)
        }
        if let tap { CFMachPortInvalidate(tap) }
        if let runLoopSource { CFRunLoopSourceInvalidate(runLoopSource) }
        tap = nil
        runLoopSource = nil

        sharedModifierFlags.clearForeign()
        sharedModifierFlags.clearDevice()
        releaseAllHolds()
        drainSynthesisQueue()
        isRunning = false
    }

    private func tearDownTap(reason: TapRecoveryPolicy.TearDownReason) {
        guard isRunning else { return }
        defer { publishStatus() }
        seizer.stop()

        physicalKeyMonitor.stop()
        physicalKeyMonitorFailed = false
        identity.stopSourceWatching()
        healthTimer?.invalidate()
        healthTimer = nil

        #if DEBUG
        cancelTapDisableForTesting()
        #endif

        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource {
            CFRunLoopRemoveSource(EngineActor.runLoop, runLoopSource, .commonModes)
        }
        if let tap { CFMachPortInvalidate(tap) }
        if let runLoopSource { CFRunLoopSourceInvalidate(runLoopSource) }
        tap = nil
        runLoopSource = nil

        sharedModifierFlags.clearForeign()
        sharedModifierFlags.clearDevice()
        releaseAllHolds()
        drainSynthesisQueue()
        isRunning = false

        notifyTapTearDown(reason, callback: onTapTearDown)
    }

    private func scheduleTearDown(reason: TapRecoveryPolicy.TearDownReason) {
        guard !tearDownScheduled else { return }
        tearDownScheduled = true
        EngineActor.enqueue { [weak self] in self?.tearDownTap(reason: reason) }
    }

    private static func monotonicNow() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    func deviceTopologyChanged() {
        identity.invalidate()
        identity.warmCache()
        physicalKeyMonitor.reset(reason: "зміна топології пристрою")
        sharedModifierFlags.clearDevice()
        releaseAllHolds()
    }

    func handleSystemSleep() {
        let held = tracker.holds.count
        physicalKeyMonitor.reset(reason: "сон системи")
        sharedModifierFlags.clearForeign()
        sharedModifierFlags.clearDevice()
        releaseAllHolds()
        resetClickSeries()
        drainSynthesisQueue()
        log("сон: примусово відпущено утримань: \(held)")
    }

    private nonisolated func log(_ message: String) {
        DiagnosticLog.write(message, to: .engine)
    }

    func updateBindings(_ bindings: [String: Action], hypershiftLayer: [String: Action] = [:]) {
        repeatTimings = Timings.KeyRepeat.read()

        execute(tracker.updateBindings(bindings, hypershiftLayer: hypershiftLayer,
                                       physicallyHeld: physicalKeyMonitor.isHeld))
    }

    func updateMacros(_ macros: [Macro], interruption: MacroInterruption) {
        let changed = macros != macroLibrary || interruption != macroInterruption
        macroLibrary = macros
        macroInterruption = interruption
        self.macros = Dictionary(macros.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if changed { stopMacros() }
    }

    private func stopMacros(except source: HoldSource? = nil) {
        let running = macroPlayer.runningSources(except: source)
        macroPlayer.stopAll(except: source)
        for stopped in running { macroFinished(stopped) }
    }

    private func macroFinished(_ source: HoldSource) {
        tracker.macroFinished(source)
        if !tracker.isPressed(source) {
            watchdogTokens.removeValue(forKey: source)
            timers[source]?.watchdog?.cancel()
            timers.removeValue(forKey: source)
        }
    }

    private func startMacro(_ source: HoldSource, macroId: UUID, playback: Action.Playback) {
        guard let macro = macros[macroId] else {
            log("макрос \(macroId) не знайдено в бібліотеці - нічого не граю")
            macroFinished(source)
            return
        }
        macroPlayer.start(macro, playback: playback, source: source)
    }

    private func interruptMacros(by source: HoldSource, keyName: String, wheelTurn: Bool = false) {
        let interruption = macroInterruption
        guard interruption.enabled else { return }
        switch interruption.mode {
        case .any: if wheelTurn { return }
        case .dedicated(let keys): if !keys.contains(keyName) { return }
        }
        stopMacros(except: source)
    }

    private static func holdSource(for key: DeviceMap.Key) -> HoldSource {
        switch key.trigger {
        case .key(let keyCode), .modifier(let keyCode): return .key(keyCode)
        case .wheel, .mouseButton: return .named(key.name)
        }
    }

    private static let watchedTypes: [CGEventType] = [
        .keyDown, .keyUp, .flagsChanged, .scrollWheel,
        .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
        .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        .otherMouseDown, .otherMouseUp, .otherMouseDragged,
    ]

    private static let mouseTypes: Set<CGEventType> = [
        .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
        .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        .otherMouseDown, .otherMouseUp, .otherMouseDragged,
    ]

    static func dragType(for type: CGEventType,
                         held: Set<Action.MouseButton>) -> CGEventType? {
        guard type == .mouseMoved else { return nil }
        for button in [Action.MouseButton.left, .right, .center] where held.contains(button) {
            return button.eventTypes.dragged
        }
        return nil
    }

    private static func dragButtonNumber(for dragged: CGEventType) -> Int64? {
        switch dragged {
        case .leftMouseDragged: return Int64(CGMouseButton.left.rawValue)
        case .rightMouseDragged: return Int64(CGMouseButton.right.rawValue)
        case .otherMouseDragged: return Int64(CGMouseButton.center.rawValue)
        default: return nil
        }
    }

    private nonisolated func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        EngineActor.assumeIsolated {
            handleOnEngine(type: type, event: event)
        }
    }

    private func handleOnEngine(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        defer { publishStatus() }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if tearDownScheduled { return nil }
            #if DEBUG
            if debugTapRecoveryNotBefore != nil { return nil }
            #endif
            let trigger: TapRecoveryPolicy.Trigger =
                type == .tapDisabledByTimeout ? .disabledByTimeout : .disabledByUserInput
            switch recovery.decide(trigger,
                                   permissionsGranted: permissionsGranted(),
                                   now: Self.monotonicNow()) {
            case .reenable:
                guard let tap else { return nil }
                reenableTap(tap)
                log(type == .tapDisabledByTimeout
                    ? "tap погашено за таймаутом, вмикаю назад; фізично відпущені утримання звільнено"
                    : "tap погашено вводом користувача, вмикаю назад; фізично відпущені утримання звільнено")
            case .tearDown(let reason):
                scheduleTearDown(reason: reason)
            }
            return nil
        }

        if event.getIntegerValueField(.eventSourceUserData) == SyntheticEventMarker.userData {
            return Unmanaged.passUnretained(event)
        }

        if Self.mouseTypes.contains(type) {
            sharedModifierFlags.recordForeign(raw: event.flags)
            let synthesizedHeld = sharedMouseButtons.held
            let held = synthesizedHeld.isEmpty
                ? tracker.heldMouseButtons
                : tracker.heldMouseButtons.union(synthesizedHeld)
            if let dragged = Self.dragType(for: type, held: held) {
                event.type = dragged
                if let number = Self.dragButtonNumber(for: dragged) {
                    event.setIntegerValueField(.mouseEventButtonNumber, value: number)
                }
            }
            event.flags = sharedModifierFlags.passThroughFlags(raw: event.flags)
            return Unmanaged.passUnretained(event)
        }

        guard identity.isFromDevice(event) else {
            if type == .flagsChanged {
                sharedModifierFlags.recordForeignModifierChange(raw: event.flags)
            } else {
                sharedModifierFlags.recordForeign(raw: event.flags)
            }
            event.flags = sharedModifierFlags.passThroughFlags(raw: event.flags)
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .keyDown, .keyUp, .flagsChanged:
            return handleKeyEvent(type: type, event: event)
        case .scrollWheel:
            return handleWheelEvent(event: event)
        default:
            return nil
        }
    }

    private func handleKeyEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))

        if type == .flagsChanged {
            sharedModifierFlags.recordDevice(
                flag: Self.modifierFlagByKeyCode[keyCode] ?? [],
                raw: event.flags
            )
        }

        let input: HoldTracker.Input
        switch type {
        case .keyDown:
            input = .keyDown(autorepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        case .keyUp:
            input = .keyUp
        case .flagsChanged:
            input = .flagsChanged(flagIsSet: Self.modifierFlagIsSet(event.flags, forKeyCode: keyCode))
        default:
            return nil
        }

        if tracker.passesThrough(input, source: .key(keyCode)) {
            event.flags = sharedModifierFlags.passThroughFlags(raw: event.flags)
            return Unmanaged.passUnretained(event)
        }

        guard let key = keysByCode[keyCode] else {
            suppressedCount += 1
            return nil
        }

        suppressedCount += 1

        if keyCode == Self.capsLockKeyCode {
            scheduleCapsLockReset()
        }

        let action = tracker.binding(for: key.name)
        lastActionDescription = "\(key.name) → \(action.describe)"
        let source = HoldSource.key(keyCode)
        if Self.isPress(input, source: source, tracker: tracker) {
            interruptMacros(by: source, keyName: key.name)
            keyPresses.press(key.name)
        }
        execute(tracker.handle(input, action: action, source: source), key: key)
        return nil
    }

    private static let capsLockKeyCode = HoldTracker.capsLockKeyCode

    private static func isPress(_ input: HoldTracker.Input, source: HoldSource,
                                tracker: HoldTracker) -> Bool {
        switch input {
        case .keyDown(let autorepeat):
            return !autorepeat
        case .keyUp:
            return false
        case .flagsChanged(let flagIsSet):
            if source == .key(capsLockKeyCode) { return true }
            return flagIsSet && !tracker.isPressed(source) && !tracker.pendingReleases.contains(source)
        }
    }

    private nonisolated func scheduleCapsLockReset() {
        for attempt in 0..<Timings.capsLockResetAttempts {
            let delay = Timings.capsLockResetDelay * Double(attempt + 1)
            synthesisQueue.asyncAfter(deadline: .now() + delay) {
                CapsLockGuard.turnOffIfNeeded()
            }
        }
    }

    private final class HoldTimers {
        var repeatTimer: DispatchSourceTimer?

        var watchdog: DispatchWorkItem?
    }

    private var watchdogTokens: [HoldSource: UUID] = [:]
    private var timers: [HoldSource: HoldTimers] = [:]

    @discardableResult
    private func execute(_ commands: [HoldTracker.Command], key: DeviceMap.Key? = nil,
                         deferringLogs: Bool = false) -> [String] {
        var releases: [HoldSnapshot] = []
        var cleanup = false
        var deferredLogs: [String] = []

        for command in commands {
            switch command {
            case .press(let payload, let modifiers, let isModifier):
                postPress(payload, modifiers: modifiers, isModifier: isModifier)

            case .release(let payload, let modifiers, let isModifier):
                releases.append(HoldSnapshot(payload: payload, modifiers: modifiers, isModifier: isModifier))

            case .startRepeat(let source, let keyCode, let modifiers):
                timers(for: source).repeatTimer = startRepeatTimer(keyCode: keyCode, modifiers: modifiers)

            case .startSequenceRepeat(let source, let steps):
                timers(for: source).repeatTimer = startSequenceRepeatTimer(steps: steps)

            case .stopRepeat(let source):
                timers[source]?.repeatTimer?.cancel()
                timers[source]?.repeatTimer = nil

            case .startWatchdog(let source), .extendWatchdog(let source):
                timers[source]?.watchdog?.cancel()
                timers(for: source).watchdog = scheduleWatchdog(for: source)

            case .stopWatchdog(let source):
                watchdogTokens.removeValue(forKey: source)
                timers[source]?.watchdog?.cancel()
                timers[source]?.repeatTimer?.cancel()
                timers.removeValue(forKey: source)

            case .playSequence(let steps):
                let synthesizer = self.synthesizer
                let generation = synthesizer.sequenceGeneration
                postSequence(steps, generation: generation)

            case .startMacro(let source, let macroId, let playback):
                startMacro(source, macroId: macroId, playback: playback)

            case .stopMacro(let source):
                macroPlayer.stop(source: source)

            case .tick(let action):
                if let key { perform(action, from: key) }

            case .releaseAllHeld:
                synthesizer.cancelSequences()
                macroPlayer.stopAll()
                cleanup = true

            case .log(let line):
                if deferringLogs {
                    deferredLogs.append(line)
                } else {
                    log(line)
                }
            }
        }

        if !releases.isEmpty || cleanup {
            releaseOnSynthesisQueue(releases, andCleanup: cleanup)
        }
        return deferredLogs
    }

    private func timers(for source: HoldSource) -> HoldTimers {
        if let existing = timers[source] { return existing }
        let created = HoldTimers()
        timers[source] = created
        return created
    }

    private final class RepeatCadenceState {
        var cadence: RepeatCadence

        init(keyCode: CGKeyCode) {
            cadence = RepeatCadence(keyCode: keyCode)
        }
    }

    private nonisolated func startRepeatTimer(keyCode: CGKeyCode,
                                              modifiers: Action.Modifiers) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: synthesisQueue)
        let timings = repeatTimings
        timer.schedule(deadline: .now() + timings.initialDelay,
                       repeating: timings.interval)
        let synthesizer = self.synthesizer
        let cadence = RepeatCadenceState(keyCode: keyCode)
        timer.setEventHandler {
            let fireAt = DispatchTime.now().uptimeNanoseconds
            synthesizer.repeatKey(keyCode: keyCode, modifiers: modifiers)
            cadence.cadence.record(
                fireAt: fireAt,
                postNanos: DispatchTime.now().uptimeNanoseconds - fireAt
            )
        }
        timer.setCancelHandler { [weak self] in
            guard let line = cadence.cadence.summaryLine else { return }
            self?.log(line)
        }
        timer.resume()
        return timer
    }

    private nonisolated func startSequenceRepeatTimer(steps: [Action.Step]) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: synthesisQueue)
        let timings = repeatTimings
        timer.schedule(deadline: .now() + timings.initialDelay,
                       repeating: timings.interval)
        let synthesizer = self.synthesizer
        let generation = synthesizer.sequenceGeneration
        timer.setEventHandler { synthesizer.playSequence(steps, generation: generation) }
        timer.resume()
        return timer
    }

    private struct HoldSnapshot: Sendable {
        let payload: HoldPayload
        let modifiers: Action.Modifiers
        let isModifier: Bool
    }

    private nonisolated func releaseOnSynthesisQueue(_ snapshots: [HoldSnapshot], andCleanup: Bool) {
        synthesisQueue.async { [synthesizer] in
            for snapshot in snapshots {
                switch snapshot.payload {
                case .key(let keyCode):
                    if snapshot.isModifier {
                        synthesizer.releaseModifier(keyCode: keyCode, extra: snapshot.modifiers)
                    } else {
                        synthesizer.release(keyCode: keyCode, modifiers: snapshot.modifiers)
                    }
                case .mouseButton(let button):
                    synthesizer.releaseMouseButton(button: button, modifiers: snapshot.modifiers)
                }
            }
            if andCleanup { synthesizer.releaseAllHeld() }
        }
    }

    private nonisolated func scheduleWatchdog(for source: HoldSource) -> DispatchWorkItem {
        let delay: TimeInterval
        switch source {
        case .key: delay = Timings.holdRecheck
        case .named: delay = Timings.holdWatchdog
        }
        let token = UUID()
        EngineActor.assumeIsolated { watchdogTokens[source] = token }
        let item = DispatchWorkItem { [weak self] in
            EngineActor.enqueue { [weak self] in
                guard let self, self.watchdogTokens[source] == token else { return }
                switch source {
                case .key(let keyCode):
                    let verdict = self.physicalKeyMonitor.check(keyCode)
                    self.execute(self.tracker.recheck(source, physicallyHeld: verdict.isHeld,
                                                      reason: verdict.reason))
                case .named:
                    self.execute(self.tracker.watchdogFired(source, after: Timings.holdWatchdog))
                }
            }
        }
        WallClockDelay.schedule(after: delay, on: .global(qos: .userInteractive), execute: item)
        return item
    }

    @discardableResult
    private func releaseAllHolds(deferringLogs: Bool = false) -> [String] {
        tracker.setFactoryHeld([])
        return execute(tracker.releaseAll(), deferringLogs: deferringLogs)
    }

    private func reenableTap(_ tap: CFMachPort) {
        sharedModifierFlags.clearForeign()
        refreshDeviceFromMonitor()
        macroPlayer.stopAll()
        let commands = tracker.releaseUnheld(physicallyHeld: physicalKeyMonitor.isHeld)
        let deferredLogs = execute(commands, deferringLogs: true)
        CGEvent.tapEnable(tap: tap, enable: true)
        for line in deferredLogs { log(line) }
        scheduleFactoryHeldRefresh(for: tap)
    }

    private func scheduleFactoryHeldRefresh(for tap: CFMachPort) {
        EngineActor.enqueue { [weak self] in
            guard let self, self.isRunning, let current = self.tap,
                  current === tap else { return }
            var factoryHeld: Set<CGKeyCode> = []
            for keyCode in self.keysByCode.keys
            where keyCode != Self.capsLockKeyCode
                && self.physicalKeyMonitor.isHeldInKernel(keyCode)
                && !self.tracker.isPressed(.key(keyCode))
                && !self.tracker.pendingReleases.contains(.key(keyCode)) {
                factoryHeld.insert(keyCode)
            }
            self.tracker.setFactoryHeld(factoryHeld)
        }
    }

    private func refreshDeviceFromMonitor() {
        if physicalKeyMonitor.openFailed {
            sharedModifierFlags.clearDevice()
        } else {
            sharedModifierFlags.restoreDevice(heldDeviceModifierFlags())
        }
    }

    private func heldDeviceModifierFlags() -> CGEventFlags {
        var flags: CGEventFlags = []
        for keyCode in keysByCode.keys {
            guard let flag = Self.modifierFlagByKeyCode[keyCode],
                  SharedModifierFlags.modifiersMask.contains(flag),
                  physicalKeyMonitor.isHeld(keyCode) else { continue }
            flags.insert(flag)
        }
        return flags
    }

    private func handleWheelEvent(event: CGEvent) -> Unmanaged<CGEvent>? {
        let rawDelta = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        guard rawDelta != 0 else { return nil }

        let inverted = NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice ?? false
        let physicalDelta = inverted ? -rawDelta : rawDelta
        let direction = physicalDelta > 0 ? 1 : -1

        if let key = keysByWheelDirection[direction] {
            interruptMacros(by: Self.holdSource(for: key), keyName: key.name, wheelTurn: true)
        }
        guard let key = keysByWheelDirection[direction],
              tracker.hasAnyBinding(key.name) else {
            event.flags = sharedModifierFlags.passThroughFlags(raw: event.flags)
            return Unmanaged.passUnretained(event)
        }

        suppressedCount += 1
        perform(tracker.binding(for: key.name), from: key)
        return nil
    }

    func performBinding(named name: String, wheelDirection: Int? = nil) {
        defer { publishStatus() }
        guard let key = keysByName[name] else { return }
        suppressedCount += 1
        if wheelDirection != nil {
            interruptMacros(by: Self.holdSource(for: key), keyName: key.name, wheelTurn: true)
        }

        if let wheelDirection, !tracker.hasAnyBinding(name) {
            lastActionDescription = String(localized: "\(key.name) → scroll")
            postScroll(wheelDirection)
            return
        }

        perform(tracker.binding(for: name), from: key)
    }

    func pressButton(named name: String) {
        defer { publishStatus() }
        guard let key = keysByName[name] else { return }
        keyPresses.press(key.name)
        suppressedCount += 1
        let action = buttonAction(for: key)
        lastActionDescription = "\(key.name) → \(action.describe)"
        interruptMacros(by: .named(name), keyName: key.name)
        execute(tracker.handle(.keyDown(autorepeat: false), action: action, source: .named(name)),
                key: key)
    }

    func releaseButton(named name: String) {
        defer { publishStatus() }
        guard keysByName[name] != nil else { return }
        suppressedCount += 1
        execute(tracker.handle(.keyUp, action: .none, source: .named(name)))
    }

    private func buttonAction(for key: DeviceMap.Key) -> Action {
        if tracker.hasAnyBinding(key.name) {
            return tracker.binding(for: key.name)
        }
        guard let button = KeyAssignment.factoryMouseButton(for: key) else { return .none }
        return .mouseButton(button: button, modifiers: [])
    }

    private func perform(_ action: Action, from key: DeviceMap.Key) {
        lastActionDescription = "\(key.name) → \(action.describe)"

        switch action {
        case .none:
            return

        case .keystroke(let keyCode, let modifiers):
            postKeystroke(keyCode, modifiers: modifiers)

        case .sequence(let steps):
            let generation = synthesizer.sequenceGeneration
            postSequence(steps, generation: generation)

        case .mouseButton(let button, let modifiers):
            postMouseClick(button, modifiers: modifiers)

        case .launchApp(let bundleId):
            launchApp(bundleId)

        case .profileSwitch(let profileId):
            requestProfileSwitch(profileId, callback: onProfileSwitch)

        case .macro(let macroId, let playback):
            let source = Self.holdSource(for: key)
            switch playback {
            case .once, .times:
                startMacro(source, macroId: macroId, playback: playback)
            case .whileHeld:
                startMacro(source, macroId: macroId, playback: .once)
            case .toggle:
                if macroPlayer.isRunning(source) {
                    macroPlayer.stop(source: source)
                } else {
                    startMacro(source, macroId: macroId, playback: playback)
                }
            }

        case .shellCommand, .hypershiftHold:
            return
        }
    }

    private static let modifierFlagByKeyCode: [CGKeyCode: CGEventFlags] = [
        0x39: .maskAlphaShift,
        0x38: .maskShift,
        0x3C: .maskShift,
        0x3B: .maskControl,
        0x3E: .maskControl,
        0x3A: .maskAlternate,
        0x3D: .maskAlternate,
        0x37: .maskCommand,
        0x36: .maskCommand,
        0x3F: .maskSecondaryFn,
    ]

    private static func modifierFlagIsSet(_ flags: CGEventFlags, forKeyCode keyCode: CGKeyCode) -> Bool {
        guard let flag = modifierFlagByKeyCode[keyCode] else { return false }
        return flags.contains(flag)
    }

    #if DEBUG
    func scheduleTapDisableForTesting() {
        guard isRunning, !tearDownScheduled, let tap,
              CGEvent.tapIsEnabled(tap: tap),
              debugTapDisableTimer == nil, debugTapRecoveryNotBefore == nil else { return }
        debugTapDisableTimer = makeTapDisableTimerForTesting()
    }

    private nonisolated func makeTapDisableTimerForTesting() -> Timer {
        CommonModeTimer.scheduleOnCurrent(interval: Timings.debugTapDisableDelay,
                                       repeats: false) { [weak self] _ in
            EngineActor.assumeIsolated {
                guard let self else { return }
                self.debugTapDisableTimer = nil
                guard self.isRunning, !self.tearDownScheduled, let tap = self.tap,
                      CGEvent.tapIsEnabled(tap: tap) else { return }
                CGEvent.tapEnable(tap: tap, enable: false)
                NSSound.beep()
                self.debugTapRecoveryNotBefore =
                    Self.monotonicNow() + Timings.debugTapDisabledDuration
                self.log("тест: tap погашено, сигнал подано; чекаю таймер здоров'я")
            }
        }
    }

    private func cancelTapDisableForTesting() {
        debugTapDisableTimer?.invalidate()
        debugTapDisableTimer = nil
        debugTapRecoveryNotBefore = nil
    }
    #endif

    private func startHealthTimer() {
        healthTimer = makeHealthTimer()
    }

    private nonisolated func makeHealthTimer() -> Timer {
        CommonModeTimer.scheduleOnCurrent(interval: Timings.tapHealthCheckInterval) { [weak self] _ in
            EngineActor.assumeIsolated {
                guard let self, !self.tearDownScheduled, let tap = self.tap else { return }
                #if DEBUG
                if let notBefore = self.debugTapRecoveryNotBefore {
                    guard Self.monotonicNow() >= notBefore else { return }
                    self.debugTapRecoveryNotBefore = nil
                }
                #endif
                if CGEvent.tapIsEnabled(tap: tap) {
                    if case .tearDown(let reason)? =
                        self.recovery.onHealthTick(permissionsGranted: self.permissionsGranted()) {
                        self.tearDownTap(reason: reason)
                    }
                } else {
                    switch self.recovery.decide(.healthCheckFoundDisabled,
                                                permissionsGranted: self.permissionsGranted(),
                                                now: Self.monotonicNow()) {
                    case .reenable:
                        self.reenableTap(tap)
                        self.log("таймер знайшов погашений tap, увімкнув назад; фізично відпущені утримання звільнено")
                    case .tearDown(let reason):
                        self.tearDownTap(reason: reason)
                    }
                }
            }
        }
    }
}
