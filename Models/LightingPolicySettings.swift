import Foundation

struct LightingPolicySettings: Equatable, Sendable {
    var offWhenDisplayOff: Bool
    var offWhenIdle: Bool
    var idleMinutes: Int

    static let `default` = LightingPolicySettings(
        offWhenDisplayOff: false, offWhenIdle: false, idleMinutes: 15)

    private enum Keys {
        static let offWhenDisplayOff = "lightingOffWhenDisplayOff"
        static let offWhenIdle = "lightingOffWhenIdle"
        static let idleMinutes = "lightingIdleMinutes"
    }

    static func load() -> LightingPolicySettings {
        let defaults = UserDefaults.standard
        let offWhenDisplayOff = defaults.object(forKey: Keys.offWhenDisplayOff) as? Bool
            ?? LightingPolicySettings.default.offWhenDisplayOff
        let offWhenIdle = defaults.object(forKey: Keys.offWhenIdle) as? Bool
            ?? LightingPolicySettings.default.offWhenIdle
        let storedMinutes = defaults.object(forKey: Keys.idleMinutes) as? Int
            ?? LightingPolicySettings.default.idleMinutes
        return LightingPolicySettings(offWhenDisplayOff: offWhenDisplayOff,
                                      offWhenIdle: offWhenIdle,
                                      idleMinutes: min(max(storedMinutes, 1), 60))
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(offWhenDisplayOff, forKey: Keys.offWhenDisplayOff)
        defaults.set(offWhenIdle, forKey: Keys.offWhenIdle)
        defaults.set(idleMinutes, forKey: Keys.idleMinutes)
    }
}

extension LightingPolicySettings: Codable {}
