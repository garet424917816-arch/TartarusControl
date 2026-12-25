import Foundation

enum KeyPaintMemory {
    static let keyPrefix = "keyPaintMemory."

    static func load(profileID: UUID, leds: [DeviceMap.LED],
                     from defaults: UserDefaults = .standard) -> KeyColors? {
        guard let data = defaults.data(forKey: key(profileID)) else { return nil }
        guard let stored = try? JSONDecoder().decode(KeyColors.self, from: data) else { return nil }
        return filtered(stored, leds: leds)
    }

    static func filtered(_ colors: KeyColors, leds: [DeviceMap.LED]) -> KeyColors {
        let validNames = Set(leds.map(\.name))
        return KeyColors(colors: colors.colors.filter { validNames.contains($0.key) })
    }

    static func save(_ colors: KeyColors, profileID: UUID,
                     to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(colors) else { return }
        defaults.set(data, forKey: key(profileID))
    }

    static func loadAll(from defaults: UserDefaults = .standard) -> [UUID: KeyColors] {
        var result: [UUID: KeyColors] = [:]
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(keyPrefix) {
            guard let id = UUID(uuidString: String(key.dropFirst(keyPrefix.count))),
                  let data = defaults.data(forKey: key),
                  let colors = try? JSONDecoder().decode(KeyColors.self, from: data)
            else { continue }
            result[id] = colors
        }
        return result
    }

    private static func key(_ profileID: UUID) -> String {
        keyPrefix + profileID.uuidString
    }
}
