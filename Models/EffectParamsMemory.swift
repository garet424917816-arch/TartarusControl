import Foundation

struct EffectParamsMemory: Codable, Sendable, Equatable {
    enum Kind: String, Codable, CaseIterable, Hashable {
        case off, staticColor, breathing, spectrum, wave, reactive
        case starlight, customFrame, fire, wheel, tidal, wave2

        init(_ effect: Profile.Lighting.Effect) {
            switch effect {
            case .off: self = .off
            case .staticColor: self = .staticColor
            case .breathing: self = .breathing
            case .spectrum: self = .spectrum
            case .wave: self = .wave
            case .reactive: self = .reactive
            case .starlight: self = .starlight
            case .customFrame: self = .customFrame
            case .fire: self = .fire
            case .wheel: self = .wheel
            case .tidal: self = .tidal
            case .wave2: self = .wave2
            }
        }
    }

    private var stored: [UUID: [Kind: Profile.Lighting.Effect]] = [:]

    init() {}

    func records(_ profileID: UUID) -> [Kind: Profile.Lighting.Effect] {
        stored[profileID] ?? [:]
    }

    mutating func setRecords(_ records: [Kind: Profile.Lighting.Effect], profileID: UUID) {
        if records.isEmpty {
            stored[profileID] = nil
        } else {
            stored[profileID] = records
        }
    }

    mutating func remember(_ effect: Profile.Lighting.Effect, profileID: UUID) {
        let kind = Kind(effect)
        guard Self.memorizes(kind) else { return }
        stored[profileID, default: [:]][kind] = effect
    }

    func recall(sameKindAs sample: Profile.Lighting.Effect,
                profileID: UUID) -> Profile.Lighting.Effect? {
        let kind = Kind(sample)
        guard Self.memorizes(kind) else { return nil }
        return stored[profileID]?[kind]
    }

    func resolve(_ sample: Profile.Lighting.Effect,
                 current: Profile.Lighting.Effect,
                 profileID: UUID) -> Profile.Lighting.Effect? {
        if Kind(current) == Kind(sample) { return current }
        return recall(sameKindAs: sample, profileID: profileID)
    }

    static func memorizes(_ effect: Profile.Lighting.Effect) -> Bool {
        memorizes(Kind(effect))
    }

    private static func memorizes(_ kind: Kind) -> Bool {
        switch kind {
        case .off, .spectrum, .customFrame:
            return false
        case .staticColor, .breathing, .wave, .reactive, .starlight,
             .fire, .wheel, .tidal, .wave2:
            return true
        }
    }
}
