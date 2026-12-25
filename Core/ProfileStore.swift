import Foundation

@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profiles: [Profile] = []

    @Published private(set) var savedProfiles: [Profile] = []

    @Published private(set) var activeProfileId: UUID?

    @Published private(set) var macros: [Macro] = []
    @Published private(set) var macroInterruption: MacroInterruption = .default

    private var persistedActiveProfileId: UUID?

    @Published private(set) var lastError: String?

    @Published private(set) var isReadOnly = false

    @Published private(set) var lightingMemory: LightingMemoryLayers

    private let fileURL: URL

    private let memoryDefaults: UserDefaults

    init(fileURL: URL? = nil, memoryDefaults: UserDefaults = .standard) {
        self.fileURL = fileURL ?? Self.defaultFileURL
        self.memoryDefaults = memoryDefaults
        lightingMemory = LightingMemoryLayers(off: EffectOffMemory.loadAll(from: memoryDefaults),
                                              paint: KeyPaintMemory.loadAll(from: memoryDefaults))
    }

    nonisolated static var defaultFileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory,
                                               in: .userDomainMask)[0]
        return support
            .appendingPathComponent("TartarusControl", isDirectory: true)
            .appendingPathComponent("profiles.json")
    }

    private func log(_ message: String) {
        DiagnosticLog.write(message,
                            to: fileURL.deletingLastPathComponent()
                                .appendingPathComponent(DiagnosticLog.Journal.profiles.fileName))
    }

    var activeProfile: Profile? {
        if let activeProfileId, let chosen = profiles.first(where: { $0.id == activeProfileId }) {
            return chosen
        }
        return profiles.first(where: \.isDefault) ?? profiles.first
    }

    func selectProfile(id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        activeProfileId = id
        let active = savedProfiles.contains { $0.id == id } ? id : persistedActiveProfileId
        _ = writeSnapshot(profiles: savedProfiles, activeProfileId: active)
    }

    func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            profiles = [Self.makeStarterProfile()]
            activeProfileId = profiles.first?.id
            macros = []
            macroInterruption = .default
            if writeSnapshot(profiles: profiles, activeProfileId: activeProfileId) {
                savedProfiles = profiles
            } else {
                savedProfiles = []
                persistedActiveProfileId = nil
            }
            return
        }

        do {
            let migrated = try Self.decode(Data(contentsOf: fileURL))
            for name in migrated.legacyRippleProfileNames {
                DiagnosticLog.write("профіль «\(name)»: ефект ripple прочитано як reactive "
                                    + "(колір збережено)", to: .engine)
            }
            for line in migrated.droppedMacroBindings {
                DiagnosticLog.write(line, to: .engine)
            }
            isReadOnly = false
            profiles = migrated.profiles
            savedProfiles = migrated.profiles
            activeProfileId = migrated.activeProfileId
            persistedActiveProfileId = migrated.activeProfileId
            macros = migrated.macros
            macroInterruption = migrated.macroInterruption
            lastError = nil
            log("load: профілів \(profiles.count) - \(profiles.map(\.name).joined(separator: ", "))")
        } catch {
            isReadOnly = true
            lastError = String(localized: "Could not read profiles.json: \(error.localizedDescription) The file is untouched, and nothing will be saved so that it is not lost. Edits in this session will not be saved.")
            log("load провалився: \(error.localizedDescription) - запис заблоковано")
            profiles = [Self.makeStarterProfile()]
            macros = []
            macroInterruption = .default
            savedProfiles = []
            activeProfileId = profiles.first?.id
            persistedActiveProfileId = nil
        }
    }

    nonisolated static func decode(_ data: Data) throws -> ProfileStoreFile {
        var file = try migrate(JSONDecoder().decode(ProfileStoreFile.self, from: data))
        file.legacyRippleProfileNames = legacyRippleProfileNames(in: data)
        file.droppedMacroBindings = droppingUnknownMacros(in: &file.profiles,
                                                          macros: file.macros)
        return file
    }

    private nonisolated static func droppingUnknownMacros(in profiles: inout [Profile],
                                                          macros: [Macro]) -> [String] {
        let known = Set(macros.map(\.id))
        var dropped: [String] = []
        func clean(_ bindings: inout [String: Action], layer: String, profileName: String) {
            for key in bindings.keys.sorted() {
                guard case .macro(let macroId, _)? = bindings[key],
                      !known.contains(macroId) else { continue }
                bindings[key] = Action.none
                dropped.append("профіль «\(profileName)», \(layer) «\(key)»: "
                               + "макрос \(macroId.uuidString.prefix(8)) не знайдено")
            }
        }
        for index in profiles.indices {
            let name = profiles[index].name
            clean(&profiles[index].keyBindings, layer: "звичайний", profileName: name)
            clean(&profiles[index].hypershiftLayer, layer: "hypershift", profileName: name)
        }
        return dropped
    }

    private nonisolated static func legacyRippleProfileNames(in data: Data) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profiles = root["profiles"] as? [[String: Any]] else { return [] }
        return profiles.compactMap { profile in
            guard let lighting = profile["lighting"] as? [String: Any],
                  lighting["red"] == nil,
                  let effect = lighting["effect"] as? [String: Any],
                  effect["type"] as? String == Profile.Lighting.Effect.legacyRippleType
            else { return nil }
            return profile["name"] as? String
        }
    }

    private nonisolated static func migrate(_ file: ProfileStoreFile) throws -> ProfileStoreFile {
        switch file.version {
        case ProfileStoreFile.currentVersion:
            return file
        case let version where version > ProfileStoreFile.currentVersion:
            throw StoreError.futureVersion(version)
        default:
            var migrated = file
            if file.version < 4 {
                migrated.profiles = migrated.profiles.map { $0.renamingKeys(Profile.renamedKeys) }
            }
            if file.version < 5 {
                migrated.profiles = migrated.profiles.map { $0.renamingKeys(Profile.renamedKeysV5) }
            }
            if file.version < 8 {
                migrated.profiles = migrated.profiles.map { $0.renamingKeys(Profile.renamedKeysV5) }
            }
            if file.version < 9 {
            }
            if file.version < 12 {
                migrated.profiles = migrated.profiles.map { profile in
                    var updated = profile
                    updated.lighting.effect = updated.lighting.effect.upgradingLegacyFireDefaults()
                    return updated
                }
            }
            if file.version < 13 {
            }
            if file.version < 14 {
            }
            if file.version < 15 {
            }
            if file.version < 16 {
            }
            if file.version < 17 {
            }
            if file.version < 18 {
            }
            if file.version < 19 {
            }
            if file.version < 20 {
            }
            migrated.version = ProfileStoreFile.currentVersion
            return migrated
        }
    }

    enum StoreError: LocalizedError {
        case futureVersion(Int)

        var errorDescription: String? {
            switch self {
            case .futureVersion(let version):
                return String(localized: "profiles.json is version \(version), but the app understands version \(ProfileStoreFile.currentVersion). The file is probably from a newer build.")
            }
        }
    }

    @discardableResult
    func saveProfile(id: UUID) -> Bool {
        guard profiles.contains(where: { $0.id == id }) else { return false }
        return commit([id])
    }

    @discardableResult
    func saveAllProfiles() -> Bool {
        commit(Set(profiles.map(\.id)))
    }

    private func commit(_ ids: Set<UUID>) -> Bool {
        let snapshotDefaultId = savedProfiles.first(where: \.isDefault)?.id

        let transferred = bindingTransferParticipants()

        var candidate = savedProfiles
        for profile in profiles where ids.contains(profile.id) {
            if let index = candidate.firstIndex(where: { $0.id == profile.id }) {
                candidate[index] = profile
            } else {
                candidate.append(profile)
            }
        }
        if !ids.isDisjoint(with: transferred) {
            for working in profiles where transferred.contains(working.id) {
                if let index = candidate.firstIndex(where: { $0.id == working.id }) {
                    candidate[index].appBinding = working.appBinding
                    candidate[index].appBundlePath = working.appBundlePath
                    candidate[index].windowTitlePrefix = working.windowTitlePrefix
                } else {
                    candidate.append(working)
                }
            }
        }

        let workingDefaultId = profiles.first(where: \.isDefault)?.id
        let workingDefaultIsSaved = workingDefaultId.map { id in
            candidate.contains { $0.id == id }
        } ?? false
        let defaultId = workingDefaultIsSaved
            ? workingDefaultId
            : (snapshotDefaultId ?? candidate.first?.id)
        for index in candidate.indices {
            candidate[index].isDefault = candidate[index].id == defaultId
        }

        let active = candidate.contains { $0.id == activeProfileId }
            ? activeProfileId
            : persistedActiveProfileId
        guard writeSnapshot(profiles: candidate, activeProfileId: active) else { return false }
        savedProfiles = candidate
        let memory = lightingMemory.commit(ids)
        for (id, effect) in memory.off {
            EffectOffMemory.save(effect, profileID: id, to: memoryDefaults)
        }
        for (id, colors) in memory.paint {
            KeyPaintMemory.save(colors, profileID: id, to: memoryDefaults)
        }
        return true
    }

    private func writeSnapshot(profiles candidate: [Profile],
                               activeProfileId active: UUID?,
                               macros macroCandidate: [Macro]? = nil,
                               interruption macroInterruptionCandidate: MacroInterruption? = nil) -> Bool {
        guard !isReadOnly else {
            log("save заблоковано: файл не прочитався при старті")
            return false
        }

        let file = ProfileStoreFile(profiles: candidate, activeProfileId: active,
                                    macros: macroCandidate ?? macros,
                                    macroInterruption: macroInterruptionCandidate ?? macroInterruption)
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(file)

            let temporary = fileURL.appendingPathExtension("tmp")
            try data.write(to: temporary, options: .atomic)
            _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: temporary)

            lastError = nil
            persistedActiveProfileId = active
            log("save: профілів \(candidate.count) - \(candidate.map(\.name).joined(separator: ", "))")
            return true
        } catch {
            lastError = String(localized: "Could not write profiles.json: \(error.localizedDescription)")
            return false
        }
    }

    private func bindingTransferParticipants() -> Set<UUID> {
        var participants: Set<UUID> = []
        for owner in savedProfiles where owner.isAppBound {
            guard let workingOwner = profiles.first(where: { $0.id == owner.id }),
                  !workingOwner.isAppBound else { continue }
            for holder in profiles where holder.id != owner.id
                && Self.bindingsCollide(owner, holder) {
                if let savedHolder = savedProfiles.first(where: { $0.id == holder.id }),
                   Self.bindingsCollide(owner, savedHolder) { continue }
                participants.insert(owner.id)
                participants.insert(holder.id)
            }
        }
        return participants
    }

    func revertProfile(id: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        let transferred = bindingTransferParticipants()
        lightingMemory.revert(id)
        if let saved = savedProfiles.first(where: { $0.id == id }) {
            profiles[index] = saved
        } else {
            guard profiles.count > 1 else { return }
            profiles.remove(at: index)
            if activeProfileId == id {
                if let persisted = persistedActiveProfileId,
                   profiles.contains(where: { $0.id == persisted }) {
                    activeProfileId = persisted
                } else {
                    activeProfileId = profiles.first?.id
                }
            }
        }

        if transferred.contains(id) {
            for other in profiles.indices where profiles[other].id != id
                && transferred.contains(profiles[other].id) {
                let saved = savedProfiles.first { $0.id == profiles[other].id }
                profiles[other].appBinding = saved?.appBinding
                profiles[other].appBundlePath = saved?.appBundlePath
                profiles[other].windowTitlePrefix = saved?.windowTitlePrefix
            }
        }

        syncDefaultFlagsWithSnapshot()
    }

    private func syncDefaultFlagsWithSnapshot() {
        guard let savedDefaultId = savedProfiles.first(where: \.isDefault)?.id,
              profiles.contains(where: { $0.id == savedDefaultId }) else { return }
        for index in profiles.indices {
            profiles[index].isDefault = profiles[index].id == savedDefaultId
        }
    }

    func hasUnsavedChanges(id: UUID) -> Bool {
        guard let working = profiles.first(where: { $0.id == id }) else { return false }
        guard let saved = savedProfiles.first(where: { $0.id == id }) else { return true }
        return working != saved || lightingMemory.isDirty(id)
    }

    var unsavedProfileIds: Set<UUID> {
        Set(profiles.filter { hasUnsavedChanges(id: $0.id) }.map(\.id))
    }

    func uniqueName(base: String) -> String {
        let taken = Set(profiles.map(\.name))
        guard taken.contains(base) else { return base }
        var index = 2
        while taken.contains("\(base) \(index)") { index += 1 }
        return "\(base) \(index)"
    }

    @discardableResult
    func addProfile(_ profile: Profile) -> Bool {
        guard !isReadOnly else { return false }
        let wasEmpty = profiles.isEmpty
        profiles.append(profile)
        if wasEmpty { activeProfileId = profile.id }
        return true
    }

    @discardableResult
    func updateProfile(_ profile: Profile) -> Bool {
        guard !isReadOnly else { return false }
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return false }
        var profile = profile
        let stored = profiles[index]
        if Profile.rebindingClearsWindowTitle(from: stored, to: profile) {
            profile.windowTitlePrefix = nil
        }
        lightingMemory.noteLightingEdit(profileID: profile.id,
                                        from: stored.lighting.effect,
                                        to: profile.lighting.effect)
        profiles[index] = profile
        return true
    }

    func setEffectOffMemory(_ effect: Profile.Lighting.Effect, profileID: UUID) {
        lightingMemory.setOff(effect, profileID: profileID)
    }

    func setKeyPaintMemory(_ colors: KeyColors, profileID: UUID) {
        lightingMemory.setPaint(colors, profileID: profileID)
    }

    func rememberEffectParams(_ effect: Profile.Lighting.Effect, profileID: UUID) {
        lightingMemory.rememberParams(effect, profileID: profileID)
    }

    @discardableResult
    func setDefaultProfile(id: UUID) -> Bool {
        guard !isReadOnly else { return false }
        guard profiles.contains(where: { $0.id == id }) else { return false }
        for index in profiles.indices {
            profiles[index].isDefault = profiles[index].id == id
        }
        return true
    }

    @discardableResult
    func removeProfile(id: UUID) -> Bool {
        guard !isReadOnly else { return false }

        guard profiles.count > 1 else { return false }

        var candidate = savedProfiles
        candidate.removeAll { $0.id == id }

        guard !candidate.isEmpty else {
            lastError = String(localized: "The last saved profile cannot be deleted. Save another profile first.")
            return false
        }

        let survivingDefaultId = profiles.first(where: { $0.isDefault && $0.id != id })?.id
        let defaultId = survivingDefaultId.flatMap { working in
            candidate.contains { $0.id == working } ? working : nil
        } ?? candidate.first?.id
        normalizeDefault(&candidate, to: defaultId)

        let newActiveId = activeProfileId == id
            ? profiles.first(where: { $0.id != id })?.id
            : activeProfileId
        let fallbackPersisted = persistedActiveProfileId == id
            ? candidate.first?.id
            : persistedActiveProfileId
        let active = candidate.contains { $0.id == newActiveId } ? newActiveId : fallbackPersisted
        guard writeSnapshot(profiles: candidate, activeProfileId: active) else { return false }

        profiles.removeAll { $0.id == id }
        savedProfiles = candidate
        normalizeDefault(&profiles, to: defaultId)
        activeProfileId = newActiveId
        return true
    }

    private func normalizeDefault(_ list: inout [Profile], to id: UUID?) {
        guard let id else { return }
        for index in list.indices {
            list[index].isDefault = list[index].id == id
        }
    }

    @discardableResult
    func saveMacro(_ macro: Macro) -> Bool {
        guard !isReadOnly else { return false }
        var updated = macros
        if let index = updated.firstIndex(where: { $0.id == macro.id }) {
            updated[index] = macro
        } else {
            updated.append(macro)
        }
        guard writeSnapshot(profiles: savedProfiles,
                            activeProfileId: persistedActiveProfileId(for: savedProfiles),
                            macros: updated) else { return false }
        macros = updated
        return true
    }

    @discardableResult
    func removeMacro(id: UUID) -> Bool {
        guard !isReadOnly else { return false }
        guard macros.contains(where: { $0.id == id }) else { return false }

        let working = MacroLibrary.removingReferences(to: id, in: profiles)
        let saved = MacroLibrary.removingReferences(to: id, in: savedProfiles)
        let updated = macros.filter { $0.id != id }

        var lines: [String] = []
        func collect(_ list: [Profile]) {
            for reference in MacroLibrary.references(to: id, in: list) {
                let line = "\(reference.profileName) · \(reference.keyName): "
                    + "макрос \(id.uuidString.prefix(8)) видалено → вимкнено"
                if !lines.contains(line) { lines.append(line) }
            }
        }
        collect(profiles)
        collect(savedProfiles)

        guard writeSnapshot(profiles: saved,
                            activeProfileId: persistedActiveProfileId(for: saved),
                            macros: updated) else { return false }
        macros = updated
        profiles = working
        savedProfiles = saved
        for line in lines { log(line) }
        return true
    }

    @discardableResult
    func setMacroInterruption(_ value: MacroInterruption) -> Bool {
        guard !isReadOnly else { return false }
        guard macroInterruption != value else { return true }
        guard writeSnapshot(profiles: savedProfiles,
                            activeProfileId: persistedActiveProfileId(for: savedProfiles),
                            interruption: value) else { return false }
        macroInterruption = value
        return true
    }

    private func persistedActiveProfileId(for candidate: [Profile]) -> UUID? {
        candidate.contains { $0.id == activeProfileId }
            ? activeProfileId
            : persistedActiveProfileId
    }

    func profile(named name: String) -> Profile? {
        profiles.first { $0.name == name }
    }

    @discardableResult
    func addImported(_ profile: Profile, named name: String) -> Bool {
        guard !isReadOnly else { return false }
        let binding = freeBinding(from: profile, excluding: nil)
        let imported = Profile(name: name,
                               appBinding: binding?.identifier,
                               appBundlePath: binding?.path,
                               windowTitlePrefix: binding?.windowTitlePrefix,
                               isDefault: false,
                               keyBindings: profile.keyBindings,
                               hypershiftLayer: profile.hypershiftLayer,
                               lighting: profile.lighting)
        let wasEmpty = profiles.isEmpty
        profiles.append(imported)
        if wasEmpty { activeProfileId = imported.id }
        return true
    }

    @discardableResult
    func overwriteImported(_ profile: Profile, named name: String) -> Bool {
        guard !isReadOnly else { return false }
        guard let index = profiles.firstIndex(where: { $0.name == name }) else { return false }
        let target = profiles[index]
        let binding: (identifier: String?, path: String?, windowTitlePrefix: String?)
        if profile.isAppBound {
            binding = freeBinding(from: profile, excluding: target.id)
                ?? (target.appBinding, target.appBundlePath, target.windowTitlePrefix)
        } else {
            binding = (target.appBinding, target.appBundlePath, target.windowTitlePrefix)
        }

        profiles[index] = Profile(id: target.id,
                                  name: target.name,
                                  appBinding: binding.identifier,
                                  appBundlePath: binding.path,
                                  windowTitlePrefix: binding.windowTitlePrefix,
                                  isDefault: target.isDefault,
                                  keyBindings: profile.keyBindings,
                                  hypershiftLayer: profile.hypershiftLayer,
                                  lighting: profile.lighting)
        return true
    }

    private func freeBinding(from profile: Profile, excluding id: UUID?)
        -> (identifier: String?, path: String?, windowTitlePrefix: String?)? {
        guard profile.isAppBound else { return (nil, nil, nil) }

        guard Self.profilesHoldingBinding(of: profile, among: profiles,
                                          excluding: id).isEmpty else { return nil }
        return (profile.appBinding, profile.appBundlePath, profile.windowTitleRule)
    }

    nonisolated static func profilesHoldingBinding(of incoming: Profile,
                                                   among profiles: [Profile],
                                                   excluding id: UUID? = nil) -> [Profile] {
        profiles.filter { $0.id != id && bindingsCollide(incoming, $0) }
    }

    private nonisolated static func bindingsCollide(_ incoming: Profile, _ existing: Profile) -> Bool {
        let sameApplication: Bool
        if let path = incoming.appBundlePath {
            sameApplication = existing.appBundlePath == path
        } else if let identifier = incoming.appBinding {
            sameApplication = existing.appBundlePath == nil && existing.appBinding == identifier
        } else {
            return false
        }
        return sameApplication && incoming.windowTitleRule == existing.windowTitleRule
    }

    private static func makeStarterProfile() -> Profile {
        Profile(name: String(localized: "General"),
                isDefault: true,
                keyBindings: DefaultBindings.testing)
    }
}
