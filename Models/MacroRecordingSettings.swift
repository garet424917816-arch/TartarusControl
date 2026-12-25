import Foundation

struct MacroRecordingSettings: Codable, Equatable, Sendable {
    enum DelayMode: String, Codable, CaseIterable, Identifiable, Sendable {
        case recorded, fixed, random, none

        var id: String { rawValue }

        var label: String {
            switch self {
            case .recorded: return String(localized: "Recorded")
            case .fixed: return String(localized: "Fixed")
            case .random: return String(localized: "Random delays")
            case .none: return String(localized: "No delays")
            }
        }
    }

    var delayMode: DelayMode = .recorded
    var fixedMs: Int = Timings.macroDefaultDelayMs
    var randomMinMs: Int = Timings.macroDefaultRandomDelayMs.lowerBound
    var randomMaxMs: Int = Timings.macroDefaultRandomDelayMs.upperBound

    static let `default` = MacroRecordingSettings()

    enum Keys {
        static let delayMode = "macroRecordDelayMode"
        static let fixedMs = "macroRecordFixedMs"
        static let randomMinMs = "macroRecordRandomMinMs"
        static let randomMaxMs = "macroRecordRandomMaxMs"
        static let all = [delayMode, fixedMs, randomMinMs, randomMaxMs]
    }

    static func load(from defaults: UserDefaults = .standard) -> MacroRecordingSettings {
        MacroRecordingSettings(
            delayMode: (defaults.object(forKey: Keys.delayMode) as? String)
                .flatMap(DelayMode.init(rawValue:)) ?? MacroRecordingSettings.default.delayMode,
            fixedMs: defaults.object(forKey: Keys.fixedMs) as? Int
                ?? MacroRecordingSettings.default.fixedMs,
            randomMinMs: defaults.object(forKey: Keys.randomMinMs) as? Int
                ?? MacroRecordingSettings.default.randomMinMs,
            randomMaxMs: defaults.object(forKey: Keys.randomMaxMs) as? Int
                ?? MacroRecordingSettings.default.randomMaxMs)
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(delayMode.rawValue, forKey: Keys.delayMode)
        defaults.set(fixedMs, forKey: Keys.fixedMs)
        defaults.set(randomMinMs, forKey: Keys.randomMinMs)
        defaults.set(randomMaxMs, forKey: Keys.randomMaxMs)
    }
}
