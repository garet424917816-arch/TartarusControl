import CoreGraphics
import Foundation

enum HoldSource: Hashable, Sendable {
    case key(CGKeyCode)
    case named(String)
}

enum HoldPayload: Equatable, Sendable {
    case key(CGKeyCode)
    case mouseButton(Action.MouseButton)
}

struct HoldTracker {
    enum Input: Equatable {
        case keyDown(autorepeat: Bool)
        case keyUp
        case flagsChanged(flagIsSet: Bool)
    }

    enum Command: Equatable {
        case press(payload: HoldPayload, modifiers: Action.Modifiers, isModifier: Bool)
        case release(payload: HoldPayload, modifiers: Action.Modifiers, isModifier: Bool)
        case startRepeat(source: HoldSource, keyCode: CGKeyCode, modifiers: Action.Modifiers)
        case startSequenceRepeat(source: HoldSource, steps: [Action.Step])
        case stopRepeat(source: HoldSource)
        case startWatchdog(source: HoldSource)
        case extendWatchdog(source: HoldSource)
        case stopWatchdog(source: HoldSource)
        case playSequence([Action.Step])
        case startMacro(source: HoldSource, macroId: UUID, playback: Action.Playback)
        case stopMacro(source: HoldSource)
        case tick(Action)
        case releaseAllHeld
        case log(String)
    }

    struct Hold: Equatable {
        let source: HoldSource
        let payload: HoldPayload
        let modifiers: Action.Modifiers
        let isModifier: Bool

        let steps: [Action.Step]?

        var macroId: UUID? = nil

        var holdsPayload: Bool { steps == nil && macroId == nil }

        var hasRepeat: Bool {
            if macroId != nil { return false }
            if steps != nil { return true }
            if case .mouseButton = payload { return false }
            return !isModifier
        }
    }

    static let capsLockKeyCode: CGKeyCode = 0x39

    private(set) var bindings: [String: Action]

    private(set) var hypershiftLayer: [String: Action]

    private(set) var hypershiftHeldBy: HoldSource?

    private(set) var holds: [HoldSource: Hold] = [:]

    private(set) var macroToggles: Set<HoldSource> = []

    private(set) var pendingReleases: Set<HoldSource> = []

    private(set) var factoryHeld: Set<CGKeyCode> = []

    private(set) var heldMouseButtons: Set<Action.MouseButton> = []

    init(bindings: [String: Action], hypershiftLayer: [String: Action] = [:]) {
        self.bindings = bindings
        self.hypershiftLayer = hypershiftLayer
    }

    var heldSources: Set<HoldSource> { Set(holds.keys) }

    func isPressed(_ source: HoldSource) -> Bool {
        holds[source] != nil || hypershiftHeldBy == source
    }

    func binding(for name: String) -> Action {
        if hypershiftHeldBy != nil, let layered = hypershiftLayer[name] {
            return layered
        }
        return bindings[name] ?? .none
    }

    func hasBaseBinding(_ name: String) -> Bool { bindings[name] != nil }

    func hasActiveLayeredBinding(_ name: String) -> Bool {
        hypershiftHeldBy != nil && hypershiftLayer[name] != nil
    }

    func hasAnyBinding(_ name: String) -> Bool {
        hasBaseBinding(name) || hasActiveLayeredBinding(name)
    }

    mutating func handle(_ input: Input, action: Action, source: HoldSource) -> [Command] {
        if pendingReleases.contains(source) {
            switch input {
            case .keyDown(let autorepeat):
                if !autorepeat { pendingReleases.remove(source) }
            case .keyUp, .flagsChanged:
                pendingReleases.remove(source)
                return []
            }
        }
        switch input {
        case .keyDown(let autorepeat):
            if autorepeat { return [] }
            if source == .key(Self.capsLockKeyCode) { return [.tick(action)] }
            return begin(action, source: source)

        case .keyUp:
            if source == .key(Self.capsLockKeyCode) { return [] }
            return end(source)

        case .flagsChanged(let flagIsSet):
            if source == .key(Self.capsLockKeyCode) { return [.tick(action)] }

            if isPressed(source) {
                return end(source)
            }
            if flagIsSet {
                return begin(action, source: source)
            }
            return []
        }
    }

    mutating func setFactoryHeld(_ keyCodes: Set<CGKeyCode>) {
        factoryHeld = keyCodes
    }

    mutating func passesThrough(_ input: Input, source: HoldSource) -> Bool {
        guard case .key(let keyCode) = source, factoryHeld.contains(keyCode) else {
            return false
        }
        switch input {
        case .keyDown(let autorepeat):
            if autorepeat { return true }
            factoryHeld.remove(keyCode)
            return false
        case .keyUp, .flagsChanged:
            factoryHeld.remove(keyCode)
            return true
        }
    }

    mutating func watchdogFired(_ source: HoldSource, after seconds: TimeInterval) -> [Command] {
        guard isPressed(source) else { return [] }
        return [.log("джерело \(Self.describe(source)) тримається понад \(Int(seconds)) с"
                     + " без keyUp - відпускаю сам")]
            + end(source)
    }

    mutating func recheck(_ source: HoldSource, physicallyHeld: Bool,
                          reason: String = "") -> [Command] {
        guard isPressed(source) else { return [] }
        if case .key = source, physicallyHeld {
            return [.extendWatchdog(source: source)]
        }
        return [.log("джерело \(Self.describe(source)) фізично не утримується"
                     + " або стан невідомий - відпускаю сам"
                     + (reason.isEmpty ? "" : "; причина: \(reason)"))]
            + end(source)
    }

    mutating func releaseUnheld(physicallyHeld: (CGKeyCode) -> Bool) -> [Command] {
        var commands: [Command] = []
        let macroSources = Set(holds.filter { $0.value.macroId != nil }.keys).union(macroToggles)
        for source in macroSources.sorted(by: { Self.sortKey($0) < Self.sortKey($1) }) {
            commands += macroToggles.remove(source) != nil ? [.stopMacro(source: source)] : end(source)
        }

        var sources = heldSources
        if let hypershiftHeldBy { sources.insert(hypershiftHeldBy) }
        var released: [HoldSource] = []
        var retained: [HoldSource] = []
        for source in sources.sorted(by: { Self.sortKey($0) < Self.sortKey($1) }) {
            if case .key(let keyCode) = source, physicallyHeld(keyCode) {
                retained.append(source)
            } else {
                released.append(source)
            }
        }

        for source in released { commands += end(source) }
        if !released.isEmpty {
            commands.append(.log("при відновленні tap відпущено утримань: \(released.count)"
                                 + " (\(released.map(Self.describe).joined(separator: ", ")))"
                                 + "; лишилось утриманими: \(retained.count)"
                                 + " (\(retained.map(Self.describe).joined(separator: ", ")))"))
        }
        if retained.isEmpty { commands.append(.releaseAllHeld) }
        return commands
    }

    mutating func releaseAll(physicallyHeld: (CGKeyCode) -> Bool = { _ in false }) -> [Command] {
        let hypershiftSource = hypershiftHeldBy
        hypershiftHeldBy = nil

        let entries = holds.sorted { Self.sortKey($0.key) < Self.sortKey($1.key) }
        var releasedSources = Set(entries.map(\.key))
        if let hypershiftSource { releasedSources.insert(hypershiftSource) }
        for source in releasedSources {
            if case .key(let keyCode) = source, physicallyHeld(keyCode) {
                pendingReleases.insert(source)
            }
        }
        let macroSources = Set(entries.filter { $0.value.macroId != nil }.map(\.key))
            .union(macroToggles)
            .sorted { Self.sortKey($0) < Self.sortKey($1) }
        holds.removeAll()
        macroToggles.removeAll()
        refreshHeldState()

        var commands: [Command] = macroSources.map { .stopMacro(source: $0) }
        if let hypershiftSource, !entries.contains(where: { $0.key == hypershiftSource }) {
            commands.append(.stopWatchdog(source: hypershiftSource))
        }
        for (source, hold) in entries {
            if hold.hasRepeat { commands.append(.stopRepeat(source: source)) }
            commands.append(.stopWatchdog(source: source))
        }

        let released = entries.filter { $0.value.holdsPayload }

        if !released.isEmpty {
            commands.append(.log("примусово відпущено утримань: \(released.count)"
                                 + " (\(released.map { Self.describe($0.key) }.joined(separator: ", ")))"))
        }
        for (_, hold) in released {
            commands.append(.release(payload: hold.payload, modifiers: hold.modifiers,
                                     isModifier: hold.isModifier))
        }
        commands.append(.releaseAllHeld)
        return commands
    }

    mutating func updateBindings(_ bindings: [String: Action],
                                 hypershiftLayer: [String: Action] = [:],
                                 physicallyHeld: (CGKeyCode) -> Bool = { _ in false }) -> [Command] {
        let commands = releaseAll(physicallyHeld: physicallyHeld)
        self.bindings = bindings
        self.hypershiftLayer = hypershiftLayer
        return commands
    }

    mutating func macroFinished(_ source: HoldSource) {
        macroToggles.remove(source)
        if holds[source]?.macroId != nil { holds.removeValue(forKey: source) }
    }

    private mutating func begin(_ action: Action, source: HoldSource) -> [Command] {
        if case .hypershiftHold = action {
            guard hypershiftHeldBy != source else { return [] }
            var commands: [Command] = []
            if let previous = hypershiftHeldBy, holds[previous] == nil {
                commands.append(.stopWatchdog(source: previous))
            }
            hypershiftHeldBy = source
            commands.append(.startWatchdog(source: source))
            return commands
        }

        guard holds[source] == nil else { return [] }

        if case .macro(let macroId, let playback) = action {
            let start = Command.startMacro(source: source, macroId: macroId, playback: playback)
            switch playback {
            case .once, .times:
                return [start]
            case .whileHeld:
                holds[source] = Hold(source: source, payload: .key(0), modifiers: [],
                                     isModifier: false, steps: nil, macroId: macroId)
                return [.startWatchdog(source: source), start]
            case .toggle:
                if macroToggles.remove(source) != nil { return [.stopMacro(source: source)] }
                macroToggles.insert(source)
                return [start]
            }
        }

        if case .sequence(let steps) = action {
            holds[source] = Hold(source: source, payload: .key(0), modifiers: [],
                                 isModifier: false, steps: steps)
            refreshHeldState()
            return [.startWatchdog(source: source),
                    .playSequence(steps),
                    .startSequenceRepeat(source: source, steps: steps)]
        }

        if case .mouseButton(let button, let modifiers) = action {
            holds[source] = Hold(source: source, payload: .mouseButton(button),
                                 modifiers: modifiers, isModifier: false, steps: nil)
            refreshHeldState()
            return [.startWatchdog(source: source),
                    .press(payload: .mouseButton(button), modifiers: modifiers, isModifier: false)]
        }

        guard case .keystroke(let keyCode, let modifiers) = action else {
            if case .profileSwitch = action { pendingReleases.insert(source) }
            return [.tick(action)]
        }

        let isModifier = ModifierState.isModifier(keyCode: keyCode)
        holds[source] = Hold(source: source, payload: .key(keyCode), modifiers: modifiers,
                             isModifier: isModifier, steps: nil)
        refreshHeldState()

        var commands: [Command] = [
            .startWatchdog(source: source),
            .press(payload: .key(keyCode), modifiers: modifiers, isModifier: isModifier),
        ]
        if !isModifier {
            commands.append(.startRepeat(source: source, keyCode: keyCode, modifiers: modifiers))
        }
        return commands
    }

    private mutating func end(_ source: HoldSource) -> [Command] {
        let heldHypershift = hypershiftHeldBy == source
        if hypershiftHeldBy == source {
            hypershiftHeldBy = nil
        }
        guard let held = holds.removeValue(forKey: source) else {
            return heldHypershift ? [.stopWatchdog(source: source)] : []
        }
        refreshHeldState()

        if held.macroId != nil { return [.stopMacro(source: source), .stopWatchdog(source: source)] }

        var commands: [Command] = []
        if held.hasRepeat { commands.append(.stopRepeat(source: source)) }
        commands.append(.stopWatchdog(source: source))

        guard held.steps == nil else { return commands }

        if !held.isModifier, case .key(let code) = held.payload,
           holds.values.contains(where: {
               $0.holdsPayload && !$0.isModifier && $0.payload == .key(code)
           }) {
            return commands
        }

        commands.append(.release(payload: held.payload, modifiers: held.modifiers,
                                 isModifier: held.isModifier))
        return commands
    }

    private mutating func refreshHeldState() {
        var buttons: Set<Action.MouseButton> = []
        for hold in holds.values {
            if case .mouseButton(let button) = hold.payload {
                buttons.insert(button)
            }
        }
        heldMouseButtons = buttons
    }

    private static func describe(_ source: HoldSource) -> String {
        switch source {
        case .key(let keyCode): return String(keyCode)
        case .named(let name): return name
        }
    }

    private static func sortKey(_ source: HoldSource) -> (Int, String) {
        switch source {
        case .key(let keyCode): return (0, String(keyCode))
        case .named(let name): return (1, name)
        }
    }
}
