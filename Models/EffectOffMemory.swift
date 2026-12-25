import Foundation

enum EffectOffMemory {
    static let keyPrefix = "effectOffMemory."

    static func load(profileID: UUID,
                     from defaults: UserDefaults = .standard) -> Profile.Lighting.Effect? {
        guard let data = defaults.data(forKey: key(profileID)) else { return nil }
        if let stored = try? JSONDecoder().decode(Stored.self, from: data),
           stored.schema >= Stored.currentSchema {
            return stored.effect
        }
        guard let effect = try? JSONDecoder().decode(Profile.Lighting.Effect.self, from: data)
        else { return nil }
        return effect.upgradingLegacyFireDefaults()
    }

    static func save(_ effect: Profile.Lighting.Effect, profileID: UUID,
                     to defaults: UserDefaults = .standard) {
        guard effect != .off else { return }
        let stored = Stored(effect: effect, schema: Stored.currentSchema)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: key(profileID))
    }

    static func loadAll(from defaults: UserDefaults = .standard) -> [UUID: Profile.Lighting.Effect] {
        var result: [UUID: Profile.Lighting.Effect] = [:]
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(keyPrefix) {
            guard let id = UUID(uuidString: String(key.dropFirst(keyPrefix.count))) else { continue }
            if let effect = load(profileID: id, from: defaults) { result[id] = effect }
        }
        return result
    }

    private struct Stored: Codable {
        let effect: Profile.Lighting.Effect
        let schema: Int
        static let currentSchema = 1
    }

    private static func key(_ profileID: UUID) -> String {
        keyPrefix + profileID.uuidString
    }
}
