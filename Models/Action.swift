import CoreGraphics
import Foundation

enum Action: Codable, Equatable {
    case none

    case keystroke(keyCode: CGKeyCode, modifiers: Modifiers)

    case sequence(steps: [Step])

    struct Step: Codable, Equatable, Hashable {
        let keyCode: CGKeyCode
        let modifiers: Modifiers

        init(keyCode: CGKeyCode, modifiers: Modifiers = []) {
            self.keyCode = keyCode
            self.modifiers = modifiers
        }
    }

    case macro(macroId: UUID, playback: Playback)

    case launchApp(bundleId: String)

    case shellCommand(String)

    case profileSwitch(profileId: UUID)

    case hypershiftHold

    case mouseButton(button: MouseButton, modifiers: Modifiers)

    enum MouseButton: String, Codable, Equatable, Hashable, CaseIterable {
        case left, right, center

        var label: String {
            switch self {
            case .left: return String(localized: "left")
            case .right: return String(localized: "right")
            case .center: return String(localized: "middle")
            }
        }

        var eventTypes: (down: CGEventType, up: CGEventType, dragged: CGEventType) {
            switch self {
            case .left: return (.leftMouseDown, .leftMouseUp, .leftMouseDragged)
            case .right: return (.rightMouseDown, .rightMouseUp, .rightMouseDragged)
            case .center: return (.otherMouseDown, .otherMouseUp, .otherMouseDragged)
            }
        }

        init?(hidButtonNumber: Int) {
            switch hidButtonNumber {
            case 0: self = .left
            case 1: self = .right
            case 2: self = .center
            default: return nil
            }
        }
    }

    struct Modifiers: OptionSet, Codable, Equatable, Hashable {
        let rawValue: Int

        init(rawValue: Int) { self.rawValue = rawValue }

        static let shift = Modifiers(rawValue: 1 << 0)
        static let control = Modifiers(rawValue: 1 << 1)
        static let option = Modifiers(rawValue: 1 << 2)
        static let command = Modifiers(rawValue: 1 << 3)

        var eventFlags: CGEventFlags {
            var flags: CGEventFlags = []
            if contains(.shift) { flags.insert(.maskShift) }
            if contains(.control) { flags.insert(.maskControl) }
            if contains(.option) { flags.insert(.maskAlternate) }
            if contains(.command) { flags.insert(.maskCommand) }
            return flags
        }

        var symbols: String {
            var parts: [String] = []
            if contains(.control) { parts.append("⌃") }
            if contains(.option) { parts.append("⌥") }
            if contains(.shift) { parts.append("⇧") }
            if contains(.command) { parts.append("⌘") }
            return parts.joined()
        }

        var count: Int { rawValue.nonzeroBitCount }

        fileprivate static let leftKeysOrdered: [(code: CGKeyCode, modifier: Modifiers)] = [
            (0x3B, .control), (0x3A, .option), (0x38, .shift), (0x37, .command),
        ]

        static func standalone(keyCode: CGKeyCode, extra: Modifiers) -> Modifiers? {
            guard let own = leftKeysOrdered.first(where: { $0.code == keyCode }) else { return nil }
            return extra.union(own.modifier)
        }
    }

    static func modifiersOnly(_ modifiers: Modifiers) -> Action? {
        guard let first = Modifiers.leftKeysOrdered.first(where: { modifiers.contains($0.modifier) })
        else { return nil }
        return .keystroke(keyCode: first.code, modifiers: modifiers.subtracting(first.modifier))
    }

    static func combinationLabel(keyCode: CGKeyCode, modifiers: Modifiers) -> String {
        if let full = Modifiers.standalone(keyCode: keyCode, extra: modifiers), full.count >= 2 {
            return full.symbols
        }
        return "\(modifiers.symbols)\(KeyNames.symbol(for: keyCode))"
    }

    private enum CodingKeys: String, CodingKey {
        case none, keystroke, sequence, macro, launchApp, shellCommand
        case profileSwitch, hypershiftHold, mouseButton
    }

    private enum KeystrokeKeys: String, CodingKey { case keyCode, modifiers }
    private enum SequenceKeys: String, CodingKey { case steps }
    private enum MacroKeys: String, CodingKey { case macroId, playback }
    private enum LaunchAppKeys: String, CodingKey { case bundleId }
    private enum ShellCommandKeys: String, CodingKey { case value = "_0" }
    private enum ProfileSwitchKeys: String, CodingKey { case profileId }
    private enum MouseButtonKeys: String, CodingKey { case button, modifiers }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let kind = container.allKeys.first else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "порожня дія"))
        }
        switch kind {
        case .none:
            self = .none
        case .keystroke:
            let payload = try container.nestedContainer(keyedBy: KeystrokeKeys.self,
                                                        forKey: .keystroke)
            self = .keystroke(keyCode: try payload.decode(CGKeyCode.self, forKey: .keyCode),
                              modifiers: try payload.decode(Modifiers.self, forKey: .modifiers))
        case .sequence:
            let payload = try container.nestedContainer(keyedBy: SequenceKeys.self,
                                                        forKey: .sequence)
            self = .sequence(steps: try payload.decode([Step].self, forKey: .steps))
        case .macro:
            let payload = try container.nestedContainer(keyedBy: MacroKeys.self, forKey: .macro)
            let macroId = try payload.decode(UUID.self, forKey: .macroId)
            let playback = try payload.decodeIfPresent(Playback.self, forKey: .playback) ?? .once
            self = .macro(macroId: macroId, playback: playback)
        case .launchApp:
            let payload = try container.nestedContainer(keyedBy: LaunchAppKeys.self,
                                                        forKey: .launchApp)
            self = .launchApp(bundleId: try payload.decode(String.self, forKey: .bundleId))
        case .shellCommand:
            let payload = try container.nestedContainer(keyedBy: ShellCommandKeys.self,
                                                        forKey: .shellCommand)
            self = .shellCommand(try payload.decode(String.self, forKey: .value))
        case .profileSwitch:
            let payload = try container.nestedContainer(keyedBy: ProfileSwitchKeys.self,
                                                        forKey: .profileSwitch)
            self = .profileSwitch(profileId: try payload.decode(UUID.self, forKey: .profileId))
        case .hypershiftHold:
            self = .hypershiftHold
        case .mouseButton:
            let payload = try container.nestedContainer(keyedBy: MouseButtonKeys.self,
                                                        forKey: .mouseButton)
            self = .mouseButton(button: try payload.decode(MouseButton.self, forKey: .button),
                                modifiers: try payload.decode(Modifiers.self,
                                                              forKey: .modifiers))
        }
    }
}

extension Action {
    var describe: String {
        switch self {
        case .none:
            return String(localized: "nothing (key disabled)")
        case .keystroke(let keyCode, let modifiers):
            return Action.combinationLabel(keyCode: keyCode, modifiers: modifiers)
        case .sequence(let steps):
            return steps
                .map { Action.combinationLabel(keyCode: $0.keyCode, modifiers: $0.modifiers) }
                .joined(separator: ", ")
        case .macro(let id, let playback):
            return String(localized: "macro \(id.uuidString.prefix(8)) · \(playback.describe)")
        case .launchApp(let bundleId):
            return String(localized: "launch \(bundleId)")
        case .shellCommand(let command):
            return String(localized: "command \(command)")
        case .profileSwitch(let id):
            return String(localized: "profile \(id.uuidString.prefix(8))")
        case .hypershiftHold:
            return String(localized: "hypershift")
        case .mouseButton(let button, let modifiers):
            return String(localized: "\(modifiers.symbols)\(button.label) mouse button")
        }
    }
}

enum KeyNames {
    struct Entry: Identifiable, Hashable {
        let code: CGKeyCode
        let symbol: String
        var id: CGKeyCode { code }
    }

    struct Section: Identifiable, Hashable {
        let title: String
        let entries: [Entry]

        var id: String { title }

        init(_ title: String, _ pairs: [(CGKeyCode, String)]) {
            self.title = title
            self.entries = pairs.map { Entry(code: $0.0, symbol: $0.1) }
        }
    }

    static let sections: [Section] = [
        Section(String(localized: "Letters"), [
            (0, "A"), (11, "B"), (8, "C"), (2, "D"), (14, "E"), (3, "F"),
            (5, "G"), (4, "H"), (34, "I"), (38, "J"), (40, "K"), (37, "L"),
            (46, "M"), (45, "N"), (31, "O"), (35, "P"), (12, "Q"), (15, "R"),
            (1, "S"), (17, "T"), (32, "U"), (9, "V"), (13, "W"), (7, "X"),
            (16, "Y"), (6, "Z"),
        ]),
        Section(String(localized: "Digits"), [
            (29, "0"), (18, "1"), (19, "2"), (20, "3"), (21, "4"),
            (23, "5"), (22, "6"), (26, "7"), (28, "8"), (25, "9"),
        ]),
        Section(String(localized: "Punctuation"), [
            (27, "-"), (24, "="), (33, "["), (30, "]"), (42, "\\"),
            (41, ";"), (39, "'"), (43, ","), (47, "."), (44, "/"), (50, "`"),
        ]),
        Section(String(localized: "Editing Keys"), [
            (36, "Return"), (48, "Tab"), (49, "Space"), (51, "Delete"),
            (117, "Forward Delete"), (53, "Esc"), (114, "Help"),
        ]),
        Section(String(localized: "Navigation"), [
            (123, "←"), (124, "→"), (126, "↑"), (125, "↓"),
            (115, "Home"), (119, "End"), (116, "Page Up"), (121, "Page Down"),
        ]),
        Section(String(localized: "Function Keys"), [
            (122, "F1"), (120, "F2"), (99, "F3"), (118, "F4"), (96, "F5"),
            (97, "F6"), (98, "F7"), (100, "F8"), (101, "F9"), (109, "F10"),
            (103, "F11"), (111, "F12"), (105, "F13"), (107, "F14"), (113, "F15"),
            (106, "F16"), (64, "F17"), (79, "F18"), (80, "F19"), (90, "F20"),
        ]),
        Section(String(localized: "Modifiers"), [
            (56, "Shift"), (60, String(localized: "Right Shift")), (59, "Control"),
            (62, String(localized: "Right Control")), (58, "Option"), (61, String(localized: "Right Option")),
            (55, "Command"), (54, String(localized: "Right Command")), (57, "Caps Lock"), (63, "Fn"),
        ]),
        Section(String(localized: "Keypad"), [
            (82, "Num 0"), (83, "Num 1"), (84, "Num 2"), (85, "Num 3"),
            (86, "Num 4"), (87, "Num 5"), (88, "Num 6"), (89, "Num 7"),
            (91, "Num 8"), (92, "Num 9"), (65, "Num ."), (67, "Num *"),
            (69, "Num +"), (78, "Num -"), (75, "Num /"), (81, "Num ="),
            (71, "Num Clear"), (76, "Num Enter"),
        ]),
        Section(String(localized: "Volume"), [
            (74, "Mute"), (73, String(localized: "Volume Down")), (72, String(localized: "Volume Up")),
        ]),
    ]

    static let all: [Entry] = sections.flatMap(\.entries)

    private static let hiddenInEditor: Set<CGKeyCode> = [56, 59, 58, 55]

    static let editorSections: [Section] = sections.map { section in
        Section(section.title, section.entries
            .filter { !hiddenInEditor.contains($0.code) }
            .map { ($0.code, $0.symbol) })
    }

    private static let byCode: [CGKeyCode: String] =
        Dictionary(all.map { ($0.code, $0.symbol) }, uniquingKeysWith: { first, _ in first })

    static func symbol(for keyCode: CGKeyCode) -> String {
        byCode[keyCode] ?? String(localized: "code \(keyCode)")
    }

    static func contains(_ keyCode: CGKeyCode) -> Bool {
        byCode[keyCode] != nil
    }
}
