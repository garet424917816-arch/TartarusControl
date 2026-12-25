import CoreGraphics
import Foundation

struct ModifierState: Equatable {
    private(set) var flags: CGEventFlags = []

    private var counts: [CGEventFlags.RawValue: Int] = [:]

    private var posted: [CGKeyCode] = []

    private var postedByFlag: [CGEventFlags.RawValue: CGKeyCode] = [:]

    var isEmpty: Bool { flags.isEmpty }

    var postedKeyCodes: [CGKeyCode] { posted }

    @discardableResult
    mutating func hold(keyCode: CGKeyCode) -> Bool {
        guard let flag = Self.flag(for: keyCode) else { return false }
        let count = counts[flag.rawValue, default: 0]
        counts[flag.rawValue] = count + 1
        guard count == 0 else { return false }
        flags.insert(flag)
        postedByFlag[flag.rawValue] = keyCode
        posted.append(keyCode)
        return true
    }

    @discardableResult
    mutating func release(keyCode: CGKeyCode) -> Bool {
        guard let flag = Self.flag(for: keyCode),
              let count = counts[flag.rawValue], count > 0 else { return false }
        guard count == 1 else {
            counts[flag.rawValue] = count - 1
            return false
        }
        counts.removeValue(forKey: flag.rawValue)
        flags.remove(flag)
        if let postedCode = postedByFlag.removeValue(forKey: flag.rawValue),
           let index = posted.lastIndex(of: postedCode) {
            posted.remove(at: index)
        }
        return true
    }

    func postedCode(for keyCode: CGKeyCode) -> CGKeyCode? {
        guard let flag = Self.flag(for: keyCode),
              counts[flag.rawValue, default: 0] > 0 else { return nil }
        return postedByFlag[flag.rawValue]
    }

    mutating func clear() {
        flags = []
        counts = [:]
        posted = []
        postedByFlag = [:]
    }

    mutating func releaseAllPosted() -> [(keyCode: CGKeyCode, flags: CGEventFlags)] {
        var released: [(keyCode: CGKeyCode, flags: CGEventFlags)] = []
        for keyCode in posted.reversed() {
            guard let flag = Self.flag(for: keyCode) else { continue }
            flags.remove(flag)
            counts.removeValue(forKey: flag.rawValue)
            released.append((keyCode, flags))
        }
        clear()
        return released
    }

    func flags(adding modifiers: Action.Modifiers) -> CGEventFlags {
        modifiers.eventFlags.union(flags)
    }

    static func flag(for keyCode: CGKeyCode) -> CGEventFlags? {
        switch keyCode {
        case 0x38, 0x3C: return .maskShift
        case 0x3B, 0x3E: return .maskControl
        case 0x3A, 0x3D: return .maskAlternate
        case 0x37, 0x36: return .maskCommand
        case 0x3F: return .maskSecondaryFn
        default: return nil
        }
    }

    static func isModifier(keyCode: CGKeyCode) -> Bool {
        flag(for: keyCode) != nil
    }

    static func keyCodes(for modifiers: Action.Modifiers) -> [CGKeyCode] {
        var codes: [CGKeyCode] = []
        if modifiers.contains(.shift) { codes.append(0x38) }
        if modifiers.contains(.control) { codes.append(0x3B) }
        if modifiers.contains(.option) { codes.append(0x3A) }
        if modifiers.contains(.command) { codes.append(0x37) }
        return codes
    }
}
