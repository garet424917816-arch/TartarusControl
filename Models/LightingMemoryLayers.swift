import Foundation

struct LightingMemoryLayers: Codable, Equatable, Sendable {
    private struct Layers: Codable, Equatable, Sendable {
        var off: [UUID: Profile.Lighting.Effect] = [:]
        var paint: [UUID: KeyColors] = [:]
        var params = EffectParamsMemory()
    }

    private var working: Layers
    private var saved: Layers

    private var edited: [UUID: [EffectParamsMemory.Kind: Profile.Lighting.Effect]] = [:]

    init(off: [UUID: Profile.Lighting.Effect] = [:], paint: [UUID: KeyColors] = [:]) {
        let layers = Layers(off: off, paint: paint)
        working = layers
        saved = layers
    }

    func off(_ profileID: UUID) -> Profile.Lighting.Effect? { working.off[profileID] }
    func paint(_ profileID: UUID) -> KeyColors? { working.paint[profileID] }
    var params: EffectParamsMemory { working.params }

    mutating func setOff(_ effect: Profile.Lighting.Effect, profileID: UUID) {
        guard effect != .off else { return }
        working.off[profileID] = effect
    }

    mutating func setPaint(_ colors: KeyColors, profileID: UUID) {
        working.paint[profileID] = colors
    }

    mutating func rememberParams(_ effect: Profile.Lighting.Effect, profileID: UUID) {
        working.params.remember(effect, profileID: profileID)
    }

    mutating func noteLightingEdit(profileID: UUID, from old: Profile.Lighting.Effect,
                                   to new: Profile.Lighting.Effect) {
        let kind = EffectParamsMemory.Kind(old)
        guard kind == EffectParamsMemory.Kind(new), old != new else { return }
        edited[profileID, default: [:]][kind] = new
    }

    func isDirty(_ profileID: UUID) -> Bool {
        !changes(profileID).isEmpty
    }

    func changes(_ profileID: UUID) -> [ProfileChange] {
        guard let kinds = edited[profileID] else { return [] }
        var items: [ProfileChange] = []

        if kinds[.customFrame] != nil {
            let workingPaint = working.paint[profileID]
            let savedPaint = saved.paint[profileID]
            if workingPaint != savedPaint {
                items.append(.paintMemory(Self.differingKeys(workingPaint, savedPaint)))
            }
        }

        if let held = working.off[profileID],
           kinds[EffectParamsMemory.Kind(held)] != nil,
           working.off[profileID] != saved.off[profileID] {
            items.append(.offMemory)
        }

        var params: [Profile.Lighting.Effect] = []
        for kind in EffectParamsMemory.Kind.allCases {
            guard let sample = kinds[kind],
                  EffectParamsMemory.memorizes(sample) else { continue }
            let value = working.params.recall(sameKindAs: sample, profileID: profileID)
            let base = saved.params.recall(sameKindAs: sample, profileID: profileID)
            if value != base, let value { params.append(value) }
        }
        if !params.isEmpty { items.append(.paramsMemory(params)) }

        return items
    }

    mutating func commit(_ ids: Set<UUID>)
        -> (off: [UUID: Profile.Lighting.Effect], paint: [UUID: KeyColors]) {
        var off: [UUID: Profile.Lighting.Effect] = [:]
        var paint: [UUID: KeyColors] = [:]
        for id in ids {
            saved.off[id] = working.off[id]
            saved.paint[id] = working.paint[id]
            saved.params.setRecords(working.params.records(id), profileID: id)
            edited[id] = nil
            if let effect = working.off[id] { off[id] = effect }
            if let colors = working.paint[id] { paint[id] = colors }
        }
        return (off, paint)
    }

    mutating func revert(_ profileID: UUID) {
        edited[profileID] = nil
        working.off[profileID] = saved.off[profileID]
        working.paint[profileID] = saved.paint[profileID]
        working.params.setRecords(saved.params.records(profileID), profileID: profileID)
    }

    private static func differingKeys(_ working: KeyColors?, _ saved: KeyColors?) -> [String] {
        let left = working?.colors ?? [:]
        let right = saved?.colors ?? [:]
        return Set(left.keys).union(right.keys)
            .filter { left[$0] != right[$0] }
            .sorted()
    }
}
