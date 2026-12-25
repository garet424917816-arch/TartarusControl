import CoreGraphics
import Foundation

enum SVGPath {
    enum ParseError: LocalizedError {
        case unsupportedCommand(Character)
        case badNumber(String)
        case missingArguments(Character)
        case unexpectedArgument(Character)

        var errorDescription: String? {
            switch self {
            case .unsupportedCommand(let command):
                return String(localized: "outline: command \(String(command)) is not supported")
            case .badNumber(let text):
                return String(localized: "outline: \(text) is not a number")
            case .missingArguments(let command):
                return String(localized: "outline: command \(String(command)) is missing numbers")
            case .unexpectedArgument(let command):
                return String(localized: "outline: command \(String(command)) takes no numbers")
            }
        }
    }

    static func parse(_ text: String) throws -> CGPath {
        var scanner = Scanner(text)
        let path = CGMutablePath()

        var current = CGPoint.zero
        var start = CGPoint.zero
        var lastCubicControl: CGPoint?
        var lastQuadControl: CGPoint?
        var command: Character = " "

        while let next = scanner.nextCommandOrNumber() {
            if let letter = next.command {
                command = letter
            } else {
                if Character(command.uppercased()) == "Z" {
                    throw ParseError.unexpectedArgument(command)
                }
                scanner.pushBack()
                if command == "M" { command = "L" }
                if command == "m" { command = "l" }
            }

            let relative = command.isLowercase
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
            }

            switch Character(command.uppercased()) {
            case "M":
                let (x, y) = try scanner.pair(command)
                current = point(x, y)
                start = current
                path.move(to: current)
                lastCubicControl = nil
                lastQuadControl = nil

            case "L":
                let (x, y) = try scanner.pair(command)
                current = point(x, y)
                path.addLine(to: current)
                lastCubicControl = nil
                lastQuadControl = nil

            case "H":
                let x = try scanner.number(command)
                current = CGPoint(x: relative ? current.x + x : x, y: current.y)
                path.addLine(to: current)
                lastCubicControl = nil
                lastQuadControl = nil

            case "V":
                let y = try scanner.number(command)
                current = CGPoint(x: current.x, y: relative ? current.y + y : y)
                path.addLine(to: current)
                lastCubicControl = nil
                lastQuadControl = nil

            case "C":
                let (x1, y1) = try scanner.pair(command)
                let (x2, y2) = try scanner.pair(command)
                let (x, y) = try scanner.pair(command)
                let control1 = point(x1, y1)
                let control2 = point(x2, y2)
                current = point(x, y)
                path.addCurve(to: current, control1: control1, control2: control2)
                lastCubicControl = control2
                lastQuadControl = nil

            case "S":
                let (x2, y2) = try scanner.pair(command)
                let (x, y) = try scanner.pair(command)
                let control1 = lastCubicControl.map {
                    CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y)
                } ?? current
                let control2 = point(x2, y2)
                current = point(x, y)
                path.addCurve(to: current, control1: control1, control2: control2)
                lastCubicControl = control2
                lastQuadControl = nil

            case "Q":
                let (x1, y1) = try scanner.pair(command)
                let (x, y) = try scanner.pair(command)
                let control = point(x1, y1)
                current = point(x, y)
                path.addQuadCurve(to: current, control: control)
                lastQuadControl = control
                lastCubicControl = nil

            case "T":
                let (x, y) = try scanner.pair(command)
                let control = lastQuadControl.map {
                    CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y)
                } ?? current
                current = point(x, y)
                path.addQuadCurve(to: current, control: control)
                lastQuadControl = control
                lastCubicControl = nil

            case "Z":
                path.closeSubpath()
                current = start
                lastCubicControl = nil
                lastQuadControl = nil

            default:
                throw ParseError.unsupportedCommand(command)
            }
        }

        if let bad = scanner.failure { throw bad }
        return path.copy() ?? path
    }

    private struct Scanner {
        private let characters: [Character]
        private var index: Int = 0
        private var previous: Int = 0
        var failure: ParseError?

        init(_ text: String) { characters = Array(text) }

        struct Token {
            let command: Character?
            let number: CGFloat?
        }

        mutating func pushBack() { index = previous }

        mutating func nextCommandOrNumber() -> Token? {
            skipSeparators()
            previous = index
            guard index < characters.count else { return nil }
            let character = characters[index]
            if character.isLetter {
                index += 1
                return Token(command: character, number: nil)
            }
            guard let value = scanNumber() else { return nil }
            return Token(command: nil, number: value)
        }

        mutating func number(_ command: Character) throws -> CGFloat {
            skipSeparators()
            previous = index
            guard let value = scanNumber() else { throw ParseError.missingArguments(command) }
            return value
        }

        mutating func pair(_ command: Character) throws -> (CGFloat, CGFloat) {
            (try number(command), try number(command))
        }

        private mutating func skipSeparators() {
            while index < characters.count,
                  characters[index] == "," || characters[index].isWhitespace {
                index += 1
            }
        }

        private mutating func scanNumber() -> CGFloat? {
            let begin = index
            if index < characters.count, characters[index] == "-" || characters[index] == "+" {
                index += 1
            }
            while index < characters.count, characters[index].isNumber || characters[index] == "." {
                index += 1
            }
            if index < characters.count, characters[index] == "e" || characters[index] == "E" {
                index += 1
                if index < characters.count, characters[index] == "-" || characters[index] == "+" {
                    index += 1
                }
                while index < characters.count, characters[index].isNumber { index += 1 }
            }
            let text = String(characters[begin..<index])
            guard let value = Double(text) else {
                failure = .badNumber(text.isEmpty ? String(localized: "empty") : text)
                return nil
            }
            return CGFloat(value)
        }
    }
}
