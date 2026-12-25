import Foundation

enum ProfileChange: Equatable, Sendable {
    case newProfile
    case name, appBinding, isDefault
    case keyBindings([String])
    case hypershift([String])
    case effect(from: Profile.Lighting.Effect, to: Profile.Lighting.Effect)
    case effectSettings(Profile.Lighting.Effect)
    case customPaint([String])
    case keyReaction
    case brightness
    case paintMemory([String])
    case offMemory
    case paramsMemory([Profile.Lighting.Effect])
    case other
}

enum ProfileChanges {
    static func list(working: Profile, saved: Profile?,
                     memory: LightingMemoryLayers) -> [ProfileChange] {
        guard let saved else { return [.newProfile] }
        var items: [ProfileChange] = []

        if working.name != saved.name { items.append(.name) }
        if working.appBinding != saved.appBinding
            || working.appBundlePath != saved.appBundlePath
            || working.windowTitlePrefix != saved.windowTitlePrefix {
            items.append(.appBinding)
        }
        if working.isDefault != saved.isDefault { items.append(.isDefault) }
        let keys = changedKeys(working.keyBindings, saved.keyBindings)
        if !keys.isEmpty { items.append(.keyBindings(keys)) }
        let hypershift = changedKeys(working.hypershiftLayer, saved.hypershiftLayer)
        if !hypershift.isEmpty { items.append(.hypershift(hypershift)) }

        let current = working.lighting.effect
        let stored = saved.lighting.effect
        if current != stored {
            if case .customFrame(let currentColors) = current,
               case .customFrame(let storedColors) = stored {
                let paint = changedKeys(currentColors, storedColors)
                if !paint.isEmpty { items.append(.customPaint(paint)) }
            } else if EffectParamsMemory.Kind(current) == EffectParamsMemory.Kind(stored) {
                items.append(.effectSettings(current))
            } else {
                items.append(.effect(from: stored, to: current))
            }
        }

        if working.lighting.keyReactions != saved.lighting.keyReactions {
            items.append(.keyReaction)
        }

        if working.lighting.brightness != saved.lighting.brightness
            || working.lighting.brightnessEnabled != saved.lighting.brightnessEnabled {
            items.append(.brightness)
        }

        items += memory.changes(working.id)
        if working != saved, items.isEmpty { items.append(.other) }
        return items
    }

    private static func changedKeys(_ working: [String: Action],
                                    _ saved: [String: Action]) -> [String] {
        Set(working.keys).union(saved.keys)
            .filter { working[$0] != saved[$0] }
            .sorted()
    }

    private static func changedKeys(_ working: KeyColors, _ saved: KeyColors) -> [String] {
        changedKeys(working.colors, saved.colors)
    }

    private static func changedKeys(_ working: [String: RGB],
                                    _ saved: [String: RGB]) -> [String] {
        Set(working.keys).union(saved.keys)
            .filter { working[$0] != saved[$0] }
            .sorted()
    }
}

extension Profile.Lighting.Effect {
    var localizedTitle: String {
        String(localized: String.LocalizationValue(stringLiteral: title))
    }
}
