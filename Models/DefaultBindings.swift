import CoreGraphics
import Foundation

enum DefaultBindings {
    static let testing: [String: Action] = [
        "01": .keystroke(keyCode: 0x00, modifiers: []),
        "02": .keystroke(keyCode: 0x01, modifiers: [.command]),
        "03": .keystroke(keyCode: 0x01, modifiers: [.shift, .command]),
        "04": .keystroke(keyCode: 0x0E, modifiers: [.shift, .command, .option]),

        "dpad-forward": .keystroke(keyCode: 0x7E, modifiers: []),
        "dpad-back": .keystroke(keyCode: 0x7D, modifiers: []),
        "dpad-left": .keystroke(keyCode: 0x7B, modifiers: []),
        "dpad-right": .keystroke(keyCode: 0x7C, modifiers: []),
        "20": .keystroke(keyCode: 0x31, modifiers: []),

        "11": .keystroke(keyCode: 0x35, modifiers: []),
        "16": .keystroke(keyCode: 0x38, modifiers: []),
        "Thumb": .keystroke(keyCode: 0x35, modifiers: []),
    ]
}
