import CoreGraphics
import Foundation

struct Macro: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var steps: [MacroStep]
}

enum MacroStep: Codable, Equatable, Sendable {
    case keyDown(keyCode: CGKeyCode)
    case keyUp(keyCode: CGKeyCode)
    case mouseDown(button: Action.MouseButton)
    case mouseUp(button: Action.MouseButton)
    case delay(ms: Int)
    case randomDelay(minMs: Int, maxMs: Int)

    private enum CodingKeys: String, CodingKey {
        case keyDown, keyUp, mouseDown, mouseUp, delay, randomDelay
    }

    private enum KeyKeys: String, CodingKey { case keyCode }
    private enum ButtonKeys: String, CodingKey { case button }
    private enum DelayKeys: String, CodingKey { case ms }
    private enum RandomDelayKeys: String, CodingKey { case minMs, maxMs }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let kind = container.allKeys.first else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "порожній крок макросу"))
        }
        switch kind {
        case .keyDown:
            let payload = try container.nestedContainer(keyedBy: KeyKeys.self, forKey: .keyDown)
            self = .keyDown(keyCode: try payload.decode(CGKeyCode.self, forKey: .keyCode))
        case .keyUp:
            let payload = try container.nestedContainer(keyedBy: KeyKeys.self, forKey: .keyUp)
            self = .keyUp(keyCode: try payload.decode(CGKeyCode.self, forKey: .keyCode))
        case .mouseDown:
            let payload = try container.nestedContainer(keyedBy: ButtonKeys.self, forKey: .mouseDown)
            self = .mouseDown(button: try payload.decode(Action.MouseButton.self,
                                                         forKey: .button))
        case .mouseUp:
            let payload = try container.nestedContainer(keyedBy: ButtonKeys.self, forKey: .mouseUp)
            self = .mouseUp(button: try payload.decode(Action.MouseButton.self,
                                                       forKey: .button))
        case .delay:
            let payload = try container.nestedContainer(keyedBy: DelayKeys.self, forKey: .delay)
            let ms = try payload.decode(Int.self, forKey: .ms)
            self = .delay(ms: min(max(ms, 0), Timings.macroMaxDelayMs))
        case .randomDelay:
            let payload = try container.nestedContainer(keyedBy: RandomDelayKeys.self,
                                                        forKey: .randomDelay)
            var minMs = try payload.decode(Int.self, forKey: .minMs)
            var maxMs = try payload.decode(Int.self, forKey: .maxMs)
            minMs = min(max(minMs, 0), Timings.macroMaxDelayMs)
            maxMs = min(max(maxMs, 0), Timings.macroMaxDelayMs)
            if minMs > maxMs { swap(&minMs, &maxMs) }
            self = .randomDelay(minMs: minMs, maxMs: maxMs)
        }
    }
}

extension Action {
    enum Playback: Codable, Equatable, Sendable {
        case once
        case times(count: Int)
        case whileHeld
        case toggle

        private enum CodingKeys: String, CodingKey {
            case once, times, whileHeld, toggle
        }

        private enum TimesKeys: String, CodingKey { case count }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            guard let kind = container.allKeys.first else {
                throw DecodingError.dataCorrupted(DecodingError.Context(
                    codingPath: decoder.codingPath, debugDescription: "порожній режим макросу"))
            }
            switch kind {
            case .once:
                self = .once
            case .times:
                let payload = try container.nestedContainer(keyedBy: TimesKeys.self,
                                                             forKey: .times)
                let count = try payload.decode(Int.self, forKey: .count)
                self = .times(count: min(max(count, 1), Timings.macroMaxRepeatCount))
            case .whileHeld:
                self = .whileHeld
            case .toggle:
                self = .toggle
            }
        }

        var describe: String {
            switch self {
            case .once: return String(localized: "once")
            case .times(let count): return String(localized: "\(count) times")
            case .whileHeld: return String(localized: "while held")
            case .toggle: return String(localized: "toggle")
            }
        }
    }
}

struct MacroInterruption: Codable, Equatable, Sendable {
    var enabled: Bool
    var mode: Mode

    enum Mode: Codable, Equatable, Sendable {
        case any
        case dedicated(keys: [String])

        private enum CodingKeys: String, CodingKey { case any, dedicated }
        private enum DedicatedKeys: String, CodingKey { case keys }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            guard let kind = container.allKeys.first else {
                throw DecodingError.dataCorrupted(DecodingError.Context(
                    codingPath: decoder.codingPath, debugDescription: "порожній режим переривання"))
            }
            switch kind {
            case .any:
                self = .any
            case .dedicated:
                let payload = try container.nestedContainer(keyedBy: DedicatedKeys.self,
                                                            forKey: .dedicated)
                let names = try payload.decode([String].self, forKey: .keys)
                var unique: [String] = []
                for name in names {
                    guard !unique.contains(name) else { continue }
                    unique.append(name)
                    if unique.count == Timings.macroInterruptionMaxKeys { break }
                }
                self = .dedicated(keys: unique)
            }
        }
    }

    static let `default` = MacroInterruption(enabled: false, mode: .any)
}
