import Foundation

struct Profile: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String

    var appBinding: String?

    var appBundlePath: String?

    var windowTitlePrefix: String?

    var isDefault: Bool

    var keyBindings: [String: Action]

    var hypershiftLayer: [String: Action]

    var lighting: Lighting

    init(id: UUID = UUID(),
         name: String,
         appBinding: String? = nil,
         appBundlePath: String? = nil,
         windowTitlePrefix: String? = nil,
         isDefault: Bool = false,
         keyBindings: [String: Action] = [:],
         hypershiftLayer: [String: Action] = [:],
         lighting: Lighting = .default) {
        self.id = id
        self.name = name
        self.appBinding = appBinding
        self.appBundlePath = appBundlePath
        self.windowTitlePrefix = windowTitlePrefix
        self.isDefault = isDefault
        self.keyBindings = keyBindings
        self.hypershiftLayer = hypershiftLayer
        self.lighting = lighting
    }

    struct Lighting: Codable, Equatable, Sendable {
        var brightness: UInt8

        var brightnessEnabled: Bool

        var effect: Effect

        private(set) var keyReactions: [EffectParamsMemory.Kind: KeyReactionSettings]

        var keyReaction: KeyReactionSettings {
            get { keyReactions[EffectParamsMemory.Kind(effect)] ?? .default }
            set {
                let kind = EffectParamsMemory.Kind(effect)
                if newValue == .default {
                    keyReactions[kind] = nil
                } else {
                    keyReactions[kind] = newValue
                }
            }
        }

        enum Effect: Codable, Equatable, Sendable {
            case off
            case staticColor(RGB)
            case breathing(ColorPair)
            case spectrum
            case wave(direction: HorizontalDirection, speed: UInt8)
            case reactive(color: RGB, duration: ReactiveDuration)
            case starlight(colors: ColorPair, duration: StarlightDuration)
            case customFrame(KeyColors)
            case fire(FireSettings)
            case wheel(WheelSettings)
            case tidal(TidalSettings)
            case wave2(Wave2Settings)

            var title: String {
                switch self {
                case .off: return "Off"
                case .staticColor: return "Static"
                case .breathing: return "Breathing"
                case .spectrum: return "Spectrum Cycling"
                case .wave: return "Wave"
                case .reactive: return "Reactive"
                case .starlight: return "Starlight"
                case .customFrame: return "Custom"
                case .fire: return "Fire"
                case .wheel: return "Wheel"
                case .tidal: return "Tidal"
                case .wave2: return "Wave 2"
                }
            }

            var usesColor1: Bool {
                switch self {
                case .off, .spectrum, .wave, .customFrame, .fire, .wheel, .wave2:
                    return false
                case .staticColor, .reactive:
                    return true
                case .breathing(let colors), .starlight(let colors, _):
                    return colors.first != nil
                case .tidal(let settings):
                    return settings.colors.first != nil
                }
            }

            var usesColor2: Bool {
                switch self {
                case .off, .spectrum, .wave, .customFrame, .fire, .wheel,
                     .staticColor, .reactive, .wave2:
                    return false
                case .breathing(let colors), .starlight(let colors, _):
                    return colors.second != nil
                case .tidal(let settings):
                    return settings.colors.second != nil
                }
            }

            var usesRandom: Bool {
                switch self {
                case .breathing, .starlight, .tidal:
                    return true
                case .off, .staticColor, .spectrum, .wave, .reactive,
                     .customFrame, .fire, .wheel, .wave2:
                    return false
                }
            }

            var usesDuration: Bool {
                switch self {
                case .reactive, .starlight:
                    return true
                case .off, .staticColor, .breathing, .spectrum, .wave,
                     .customFrame, .fire, .wheel, .tidal, .wave2:
                    return false
                }
            }

            var usesDirection: Bool {
                switch self {
                case .wave, .tidal:
                    return true
                case .off, .staticColor, .breathing, .spectrum, .reactive,
                     .starlight, .customFrame, .fire, .wheel, .wave2:
                    return false
                }
            }

            var isHostRendered: Bool {
                switch self {
                case .fire, .wheel, .tidal, .wave2:
                    return true
                case .off, .staticColor, .breathing, .spectrum, .wave,
                     .reactive, .starlight, .customFrame:
                    return false
                }
            }

            var supportsKeyReaction: Bool {
                switch self {
                case .off, .reactive:
                    return false
                case .staticColor, .breathing, .spectrum, .wave,
                     .starlight, .customFrame, .fire, .wheel, .tidal, .wave2:
                    return true
                }
            }

            var isFire: Bool {
                if case .fire = self { return true }
                return false
            }

            var primaryColor: RGB? {
                switch self {
                case .off, .spectrum, .wave, .customFrame, .fire, .wheel, .wave2:
                    return nil
                case .staticColor(let color), .reactive(let color, _):
                    return color
                case .breathing(let colors), .starlight(let colors, _):
                    return colors.first
                case .tidal(let settings):
                    return settings.colors.first
                }
            }

            private enum CodingKeys: String, CodingKey {
                case type, color, colors, direction, speed, duration, keyColors
                case stepInterval, cold, hot, intensity
                case gradient, customGradient, counterclockwise, center, inward
                case pauseSeconds, width, split, angle
            }

            private enum Kind: String, Codable {
                case off, staticColor, breathing, spectrum, wave, reactive
                case starlight, customFrame, fire, wheel, tidal, wave2
            }

            static let legacyRippleType = "ripple"

            static let defaultReactiveDuration: ReactiveDuration = .mediumShort

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                let raw = try container.decode(String.self, forKey: .type)
                if raw == Self.legacyRippleType {
                    self = .reactive(color: try container.decode(RGB.self, forKey: .color),
                                     duration: Self.defaultReactiveDuration)
                    return
                }
                guard let kind = Kind(rawValue: raw) else {
                    throw DecodingError.dataCorruptedError(
                        forKey: .type, in: container,
                        debugDescription: "невідомий ефект підсвітки \"\(raw)\"")
                }

                switch kind {
                case .off:
                    self = .off
                case .staticColor:
                    self = .staticColor(try container.decode(RGB.self, forKey: .color))
                case .breathing:
                    self = .breathing(try container.decode(ColorPair.self, forKey: .colors))
                case .spectrum:
                    self = .spectrum
                case .wave:
                    let direction = try container.decodeIfPresent(HorizontalDirection.self,
                                                                  forKey: .direction) ?? .right
                    let speed = try container.decodeIfPresent(UInt8.self, forKey: .speed)
                        ?? Lighting.defaultSpeed
                    self = .wave(direction: direction, speed: Lighting.clampSpeed(speed))
                case .reactive:
                    let duration = try container.decodeIfPresent(ReactiveDuration.self,
                                                                 forKey: .duration)
                        ?? Self.defaultReactiveDuration
                    self = .reactive(color: try container.decode(RGB.self, forKey: .color),
                                     duration: duration)
                case .starlight:
                    let duration = try container.decodeIfPresent(StarlightDuration.self,
                                                                 forKey: .duration) ?? .medium
                    self = .starlight(colors: try container.decode(ColorPair.self, forKey: .colors),
                                      duration: duration)
                case .customFrame:
                    self = .customFrame(try container.decode(KeyColors.self, forKey: .keyColors))
                case .fire:
                    let stepInterval = try container.decodeIfPresent(TimeInterval.self,
                                                                     forKey: .stepInterval)
                        ?? FireSettings.default.stepInterval
                    let cold = try container.decodeIfPresent(RGB.self, forKey: .cold)
                        ?? FireSettings.default.cold
                    let hot = try container.decodeIfPresent(RGB.self, forKey: .hot)
                        ?? FireSettings.default.hot
                    let intensity = try container.decodeIfPresent(Double.self, forKey: .intensity)
                        ?? 0
                    self = .fire(FireSettings(stepInterval: FireSettings.clampStepInterval(stepInterval),
                                              cold: cold, hot: hot, intensity: intensity))
                case .wheel:
                    self = .wheel(try WheelSettings(from: decoder))
                case .tidal:
                    self = .tidal(try TidalSettings(from: decoder))
                case .wave2:
                    self = .wave2(try Wave2Settings(from: decoder))
                }
            }

            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                switch self {
                case .off:
                    try container.encode(Kind.off, forKey: .type)
                case .staticColor(let color):
                    try container.encode(Kind.staticColor, forKey: .type)
                    try container.encode(color, forKey: .color)
                case .breathing(let colors):
                    try container.encode(Kind.breathing, forKey: .type)
                    try container.encode(colors, forKey: .colors)
                case .spectrum:
                    try container.encode(Kind.spectrum, forKey: .type)
                case .wave(let direction, let speed):
                    try container.encode(Kind.wave, forKey: .type)
                    try container.encode(direction, forKey: .direction)
                    try container.encode(speed, forKey: .speed)
                case .reactive(let color, let duration):
                    try container.encode(Kind.reactive, forKey: .type)
                    try container.encode(color, forKey: .color)
                    try container.encode(duration, forKey: .duration)
                case .starlight(let colors, let duration):
                    try container.encode(Kind.starlight, forKey: .type)
                    try container.encode(colors, forKey: .colors)
                    try container.encode(duration, forKey: .duration)
                case .customFrame(let keyColors):
                    try container.encode(Kind.customFrame, forKey: .type)
                    try container.encode(keyColors, forKey: .keyColors)
                case .fire(let settings):
                    try container.encode(Kind.fire, forKey: .type)
                    try container.encode(settings.stepInterval, forKey: .stepInterval)
                    try container.encode(settings.cold, forKey: .cold)
                    try container.encode(settings.hot, forKey: .hot)
                    try container.encode(settings.intensity, forKey: .intensity)
                case .wheel(let settings):
                    try container.encode(Kind.wheel, forKey: .type)
                    try settings.encode(to: encoder)
                case .tidal(let settings):
                    try container.encode(Kind.tidal, forKey: .type)
                    try settings.encode(to: encoder)
                case .wave2(let settings):
                    try container.encode(Kind.wave2, forKey: .type)
                    try settings.encode(to: encoder)
                }
            }
        }

        static let fastestSpeed: UInt8 = 0x10
        static let slowestSpeed: UInt8 = 0xFF
        static let defaultSpeed: UInt8 = 0x70

        static func clampSpeed(_ speed: UInt8) -> UInt8 {
            min(max(speed, fastestSpeed), slowestSpeed)
        }

        static let `default` = Lighting(brightness: 160,
                                        effect: .staticColor(RGB(red: 0, green: 200, blue: 120)))

        init(brightness: UInt8, brightnessEnabled: Bool = true, effect: Effect,
             keyReaction: KeyReactionSettings = .default) {
            self.brightness = brightness
            self.brightnessEnabled = brightnessEnabled
            self.effect = effect
            self.keyReactions = keyReaction == .default
                ? [:]
                : [EffectParamsMemory.Kind(effect): keyReaction]
        }

        var activeKeyReaction: KeyReactionSettings? {
            guard keyReaction.isEnabled, effect.supportsKeyReaction else { return nil }
            return keyReaction
        }

        var isHostRendered: Bool {
            effect.isHostRendered || activeKeyReaction != nil
        }

        var brightnessPercent: Int {
            get { Int((Double(brightness) * 100 / 255).rounded()) }
            set {
                let percent = Double(min(max(newValue, 0), 100))
                brightness = UInt8((percent * 255 / 100).rounded())
            }
        }

        var displayColor: RGB {
            effect.primaryColor ?? RGB(red: 0, green: 200, blue: 120)
        }

        mutating func setPrimaryColor(_ color: RGB) {
            switch effect {
            case .staticColor:
                effect = .staticColor(color)
            case .breathing(let colors):
                effect = .breathing(colors.replacingFirst(with: color))
            case .reactive(_, let duration):
                effect = .reactive(color: color, duration: duration)
            case .starlight(let colors, let duration):
                effect = .starlight(colors: colors.replacingFirst(with: color), duration: duration)
            case .tidal(let settings):
                effect = .tidal(TidalSettings(speed: settings.speed,
                                              colors: settings.colors.replacingFirst(with: color),
                                              inward: settings.inward,
                                              center: settings.center))
            case .off, .spectrum, .wave, .customFrame, .fire, .wheel, .wave2:
                effect = .staticColor(color)
            }
        }

        private enum CodingKeys: String, CodingKey {
            case brightness, brightnessEnabled, effect, keyReaction, keyReactions, red
        }

        private static func sample(for kind: EffectParamsMemory.Kind) -> Effect {
            switch kind {
            case .off: return .off
            case .staticColor: return .staticColor(.black)
            case .breathing: return .breathing(.random)
            case .spectrum: return .spectrum
            case .wave: return .wave(direction: .right, speed: defaultSpeed)
            case .reactive: return .reactive(color: .black, duration: .mediumShort)
            case .starlight: return .starlight(colors: .random, duration: .medium)
            case .customFrame: return .customFrame(KeyColors())
            case .fire: return .fire(.default)
            case .wheel: return .wheel(.default)
            case .tidal: return .tidal(.default)
            case .wave2: return .wave2(.default)
            }
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if container.contains(.red) {
                self = try LegacyLighting(from: decoder).converted
                return
            }
            brightness = try container.decode(UInt8.self, forKey: .brightness)
            brightnessEnabled = try container.decodeIfPresent(Bool.self, forKey: .brightnessEnabled)
                ?? true
            effect = try container.decode(Effect.self, forKey: .effect)
            var reactions: [EffectParamsMemory.Kind: KeyReactionSettings] = [:]
            if let object = try container.decodeIfPresent([String: KeyReactionSettings].self,
                                                           forKey: .keyReactions) {
                for (name, settings) in object {
                    guard let kind = EffectParamsMemory.Kind(rawValue: name),
                          settings != .default else { continue }
                    reactions[kind] = settings
                }
            } else if let legacy = try container.decodeIfPresent(KeyReactionSettings.self,
                                                                 forKey: .keyReaction),
                      legacy != .default {
                for kind in EffectParamsMemory.Kind.allCases
                where Self.sample(for: kind).supportsKeyReaction {
                    reactions[kind] = legacy
                }
            }
            keyReactions = reactions
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(brightness, forKey: .brightness)
            try container.encode(brightnessEnabled, forKey: .brightnessEnabled)
            try container.encode(effect, forKey: .effect)
            if !keyReactions.isEmpty {
                var object: [String: KeyReactionSettings] = [:]
                for (kind, settings) in keyReactions {
                    object[kind.rawValue] = settings
                }
                try container.encode(object, forKey: .keyReactions)
            }
        }
    }

    var isAppBound: Bool {
        appBinding != nil || appBundlePath != nil
    }

    var windowTitleRule: String? {
        guard let trimmed = windowTitlePrefix?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }

    static func rebindingClearsWindowTitle(from old: Profile, to new: Profile) -> Bool {
        old.appBinding != new.appBinding || old.appBundlePath != new.appBundlePath
    }

    func releasingAppBinding() -> Profile {
        var released = self
        released.appBinding = nil
        released.appBundlePath = nil
        released.windowTitlePrefix = nil
        return released
    }

    func matchesApplication(bundleId: String?, path: String?) -> Bool {
        if let appBundlePath { return path == appBundlePath }
        guard let appBinding else { return false }
        return bundleId == appBinding
    }

    func duplicated(named name: String) -> Profile {
        Profile(name: name,
                keyBindings: keyBindings,
                hypershiftLayer: hypershiftLayer,
                lighting: lighting)
    }

    static let renamedKeys: [String: String] = {
        var map = Dictionary(uniqueKeysWithValues: (1...20).map {
            ("G\($0)", String(format: "%02d", $0))
        })
        map["G21"] = "round-button"
        return map
    }()

    static let renamedKeysV5: [String: String] = ["round-button": "Thumb"]

    func renamingKeys(_ table: [String: String]) -> Profile {
        func rename(_ bindings: [String: Action]) -> [String: Action] {
            var result: [String: Action] = [:]
            for (key, value) in bindings where table[key] == nil {
                result[key] = value
            }
            for key in bindings.keys.sorted() {
                guard let newKey = table[key], result[newKey] == nil else { continue }
                result[newKey] = bindings[key]
            }
            return result
        }
        var copy = self
        copy.keyBindings = rename(keyBindings)
        copy.hypershiftLayer = rename(hypershiftLayer)
        return copy
    }
}

struct LegacyLighting: Decodable {
    var red: UInt8
    var green: UInt8
    var blue: UInt8
    var brightness: UInt8

    var effect: String { kind.rawValue }

    private let kind: Kind

    private enum Kind: String, Decodable {
        case off, staticColor, breathing, spectrum, wave
    }

    var effectSpeed: UInt8?

    private enum CodingKeys: String, CodingKey {
        case red, green, blue, brightness, effect, effectSpeed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        red = try container.decode(UInt8.self, forKey: .red)
        green = try container.decode(UInt8.self, forKey: .green)
        blue = try container.decode(UInt8.self, forKey: .blue)
        brightness = try container.decode(UInt8.self, forKey: .brightness)
        kind = try container.decode(Kind.self, forKey: .effect)
        effectSpeed = try container.decodeIfPresent(UInt8.self, forKey: .effectSpeed)
    }

    var converted: Profile.Lighting {
        let color = RGB(red: red, green: green, blue: blue)
        let effect: Profile.Lighting.Effect
        switch kind {
        case .off:
            effect = .off
        case .staticColor:
            effect = .staticColor(color)
        case .breathing:
            effect = .breathing(.one(color))
        case .spectrum:
            effect = .spectrum
        case .wave:
            effect = .wave(direction: .right,
                           speed: Profile.Lighting.clampSpeed(
                               effectSpeed ?? Profile.Lighting.defaultSpeed))
        }
        return Profile.Lighting(brightness: brightness,
                                brightnessEnabled: true,
                                effect: effect)
    }
}

struct ProfileStoreFile: Codable {
    static let currentVersion = 20

    var version: Int
    var profiles: [Profile]
    var activeProfileId: UUID?

    var macros: [Macro]
    var macroInterruption: MacroInterruption

    var legacyRippleProfileNames: [String] = []

    var droppedMacroBindings: [String] = []

    private enum CodingKeys: String, CodingKey {
        case version, profiles, activeProfileId, macros, macroInterruption
    }

    init(version: Int = ProfileStoreFile.currentVersion,
         profiles: [Profile],
         activeProfileId: UUID? = nil,
         macros: [Macro] = [],
         macroInterruption: MacroInterruption = .default) {
        self.version = version
        self.profiles = profiles
        self.activeProfileId = activeProfileId
        self.macros = macros
        self.macroInterruption = macroInterruption
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        profiles = try container.decode([Profile].self, forKey: .profiles)
        activeProfileId = try container.decodeIfPresent(UUID.self, forKey: .activeProfileId)
        macros = try container.decodeIfPresent([Macro].self, forKey: .macros) ?? []
        macroInterruption = try container.decodeIfPresent(MacroInterruption.self,
                                                          forKey: .macroInterruption)
            ?? .default
    }
}

extension Profile.Lighting.Effect {
    func upgradingLegacyFireDefaults() -> Profile.Lighting.Effect {
        guard case .fire(let settings) = self,
              settings.cold == FireSettings.legacyCold,
              settings.hot == FireSettings.legacyHot else { return self }
        return .fire(FireSettings(stepInterval: settings.stepInterval,
                                  cold: FireSettings.defaultCold,
                                  hot: FireSettings.defaultHot,
                                  intensity: settings.intensity))
    }
}
