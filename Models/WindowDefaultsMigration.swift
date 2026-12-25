import Foundation

enum WindowDefaultsMigration {
    static let windowSuiteName = "photo.redkov.TartarusControl.window"

    @discardableResult
    static func moveLightingMemory(from window: UserDefaults, to engine: UserDefaults) -> Int {
        let memoryPrefixes = [EffectOffMemory.keyPrefix, KeyPaintMemory.keyPrefix]
        let keys = window.dictionaryRepresentation().keys.filter { key in
            memoryPrefixes.contains { key.hasPrefix($0) }
        }
        var moved = 0
        for key in keys {
            guard let data = window.data(forKey: key) else { continue }
            engine.set(data, forKey: key)
            window.removeObject(forKey: key)
            moved += 1
        }
        return moved
    }

    @discardableResult
    static func moveMacroRecordingSettings(from window: UserDefaults, to engine: UserDefaults) -> Int {
        var moved = 0
        for key in MacroRecordingSettings.Keys.all {
            guard let value = window.object(forKey: key) else { continue }
            engine.set(value, forKey: key)
            window.removeObject(forKey: key)
            moved += 1
        }
        return moved
    }
}
