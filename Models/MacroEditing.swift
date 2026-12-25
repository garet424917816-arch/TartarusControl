import CoreGraphics
import Foundation

enum MacroEditing {
    static let undoLimit = 100

    static func pressSteps(code: CGKeyCode,
                           modifiers: Action.Modifiers) -> [MacroStep] {
        let codes = ModifierState.keyCodes(for: modifiers)
        return codes.map { .keyDown(keyCode: $0) }
            + [.keyDown(keyCode: code), .keyUp(keyCode: code)]
            + codes.reversed().map { .keyUp(keyCode: $0) }
    }

    static func clickSteps(button: Action.MouseButton) -> [MacroStep] {
        [.mouseDown(button: button), .mouseUp(button: button)]
    }

    static func insertionIndex(selection: IndexSet, count: Int) -> Int {
        let last = selection.filter { $0 >= 0 && $0 < count }.max()
        return last.map { $0 + 1 } ?? max(count, 0)
    }

    static func inserting(_ new: [MacroStep], at index: Int,
                          into steps: [MacroStep]) -> [MacroStep] {
        var result = steps
        result.insert(contentsOf: new, at: min(max(index, 0), steps.count))
        return result
    }

    static func removing(_ indices: IndexSet,
                         from steps: [MacroStep]) -> [MacroStep] {
        steps.enumerated().filter { !indices.contains($0.offset) }.map(\.element)
    }

    static func duplicating(_ indices: IndexSet, in steps: [MacroStep])
        -> (steps: [MacroStep], selection: IndexSet) {
        let valid = indices.filter { steps.indices.contains($0) }
        guard let last = valid.max() else { return (steps, []) }
        let position = last + 1
        var result = steps
        result.insert(contentsOf: valid.map { steps[$0] }, at: position)
        return (result, IndexSet(integersIn: position..<(position + valid.count)))
    }

    static func moving(_ indices: IndexSet, to destination: Int,
                       in steps: [MacroStep]) -> [MacroStep] {
        guard !indices.isEmpty,
              indices.allSatisfy({ steps.indices.contains($0) }),
              destination >= 0, destination <= steps.count else { return steps }
        var moving: [MacroStep] = []
        var remaining = steps
        for index in indices.reversed() {
            moving.insert(remaining.remove(at: index), at: 0)
        }
        let before = indices.count(in: 0..<destination)
        remaining.insert(contentsOf: moving, at: destination - before)
        return remaining
    }

    static func settingDelay(at index: Int, ms: Int,
                             in steps: [MacroStep]) -> [MacroStep] {
        guard steps.indices.contains(index), case .delay = steps[index] else { return steps }
        var result = steps
        result[index] = .delay(ms: min(max(ms, 0), Timings.macroMaxDelayMs))
        return result
    }

    static func settingRandomDelay(at index: Int, minMs: Int, maxMs: Int,
                                   in steps: [MacroStep]) -> [MacroStep] {
        guard steps.indices.contains(index), case .randomDelay = steps[index] else { return steps }
        var low = min(max(minMs, 0), Timings.macroMaxDelayMs)
        var high = min(max(maxMs, 0), Timings.macroMaxDelayMs)
        if low > high { swap(&low, &high) }
        var result = steps
        result[index] = .randomDelay(minMs: low, maxMs: high)
        return result
    }

    static func totalDuration(_ steps: [MacroStep]) -> (minMs: Int, maxMs: Int) {
        var minimum = 0
        var maximum = 0
        for step in steps {
            switch step {
            case .delay(let ms):
                minimum += ms
                maximum += ms
            case .randomDelay(let low, let high):
                minimum += low
                maximum += high
            case .keyDown, .keyUp, .mouseDown, .mouseUp:
                break
            }
        }
        return (minimum, maximum)
    }

    static func clickSelection(current: IndexSet, anchor: Int?, clicked: Int,
                               command: Bool, shift: Bool)
        -> (selection: IndexSet, anchor: Int?) {
        if shift, let anchor {
            let range = min(anchor, clicked)...max(anchor, clicked)
            var selection = command ? current : IndexSet()
            selection.insert(integersIn: range)
            return (selection, anchor)
        }
        if command {
            var selection = current
            if selection.contains(clicked) {
                selection.remove(clicked)
            } else {
                selection.insert(clicked)
            }
            return (selection, clicked)
        }
        return (IndexSet(integer: clicked), clicked)
    }

    static func dropDestination(y: CGFloat, rowHeight: CGFloat, count: Int) -> Int {
        guard y.isFinite, rowHeight > 0, count > 0 else { return 0 }
        let index = Int((y / rowHeight + rowMidpointFraction).rounded(.down))
        return min(max(index, 0), count)
    }

    private static let rowMidpointFraction: CGFloat = 0.5
}

struct MacroUndoHistory: Equatable {
    private var undoStack: [[MacroStep]] = []
    private var redoStack: [[MacroStep]] = []

    mutating func record(_ before: [MacroStep]) {
        undoStack.append(before)
        if undoStack.count > MacroEditing.undoLimit {
            undoStack.removeFirst(undoStack.count - MacroEditing.undoLimit)
        }
        redoStack.removeAll()
    }

    mutating func undo(current: [MacroStep]) -> [MacroStep]? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    mutating func redo(current: [MacroStep]) -> [MacroStep]? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
}

enum MacroLibrary {
    static func filtered(_ macros: [Macro], query: String) -> [Macro] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched = needle.isEmpty ? macros : macros.filter {
            $0.name.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        return matched.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    static func uniqueName(base: String, existing: [Macro]) -> String {
        let taken = Set(existing.map { $0.name.lowercased() })
        guard taken.contains(base.lowercased()) else { return base }
        var index = 2
        while taken.contains("\(base) \(index)".lowercased()) { index += 1 }
        return "\(base) \(index)"
    }

    static func canRename(_ id: UUID, to name: String, in macros: [Macro]) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return !macros.contains {
            $0.id != id && $0.name.lowercased() == trimmed.lowercased()
        }
    }

    static func references(to id: UUID, in profiles: [Profile]) -> [MacroReference] {
        var result: [MacroReference] = []
        for profile in profiles {
            for (hypershift, bindings) in [(false, profile.keyBindings),
                                           (true, profile.hypershiftLayer)] {
                let keys = bindings.keys.sorted {
                    $0.localizedStandardCompare($1) == .orderedAscending
                }
                for key in keys {
                    guard case .macro(let macroId, _)? = bindings[key],
                          macroId == id else { continue }
                    result.append(MacroReference(profileId: profile.id,
                                                 profileName: profile.name,
                                                 keyName: key,
                                                 hypershift: hypershift))
                }
            }
        }
        return result
    }

    static func removingReferences(to id: UUID, in profiles: [Profile]) -> [Profile] {
        func cleaned(_ bindings: inout [String: Action]) {
            for key in bindings.keys.sorted() {
                guard case .macro(let macroId, _)? = bindings[key], macroId == id else { continue }
                bindings[key] = Action.none
            }
        }
        return profiles.map { profile in
            var updated = profile
            cleaned(&updated.keyBindings)
            cleaned(&updated.hypershiftLayer)
            return updated
        }
    }
}

struct MacroReference: Equatable {
    let profileId: UUID
    let profileName: String
    let keyName: String
    let hypershift: Bool
}
