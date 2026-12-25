import Foundation

enum KeyReaction: String, Codable, CaseIterable, Sendable {
    case dark
    case light
    case random
}

struct KeyReactionSettings: Codable, Equatable, Sendable {
    let isEnabled: Bool
    let style: KeyReaction
    let speed: Double
    let width: Double
    let ringCount: Int

    static let `default` = KeyReactionSettings()

    init(isEnabled: Bool = false,
         style: KeyReaction = .dark,
         speed: Double = Timings.KeyRipple.speedDefault,
         width: Double = Timings.KeyRipple.widthDefault,
         ringCount: Int = Timings.KeyRipple.ringCountDefault) {
        self.isEnabled = isEnabled
        self.style = style
        self.speed = Self.clamped(speed,
                                  minimum: Timings.KeyRipple.speedMinimum,
                                  maximum: Timings.KeyRipple.speedMaximum,
                                  fallback: Timings.KeyRipple.speedDefault)
        self.width = Self.clamped(width,
                                  minimum: Timings.KeyRipple.widthMinimum,
                                  maximum: Timings.KeyRipple.widthMaximum,
                                  fallback: Timings.KeyRipple.widthDefault)
        self.ringCount = min(max(ringCount, Timings.KeyRipple.ringCountMinimum),
                             Timings.KeyRipple.ringCountMaximum)
    }

    private static func clamped(_ value: Double, minimum: Double, maximum: Double,
                                fallback: Double) -> Double {
        guard !value.isNaN else { return fallback }
        return (min(max(value, minimum), maximum) * 100).rounded() / 100
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled, style, speed, width, ringCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false,
            style: try container.decodeIfPresent(KeyReaction.self, forKey: .style) ?? .dark,
            speed: try container.decodeIfPresent(Double.self, forKey: .speed)
                ?? Timings.KeyRipple.speedDefault,
            width: try container.decodeIfPresent(Double.self, forKey: .width)
                ?? Timings.KeyRipple.widthDefault,
            ringCount: try container.decodeIfPresent(Int.self, forKey: .ringCount)
                ?? Timings.KeyRipple.ringCountDefault
        )
    }
}
