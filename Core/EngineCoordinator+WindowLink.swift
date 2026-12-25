import AppKit
import Combine
import Foundation

@MainActor
final class EngineCoordinatorWindowLinkHost: WindowLinkHost {
    private let coordinator: EngineCoordinator
    private let permissions: Permissions

    let changes: AnyPublisher<Void, Never>
    let frames: AnyPublisher<Frame?, Never>

    private var lightingPolicy: LightingPolicySettings

    private var savedColors: SavedColors

    private var macroRecording: MacroRecordingSettings

    private var isQuitScheduled = false

    init(coordinator: EngineCoordinator, permissions: Permissions) {
        self.coordinator = coordinator
        self.permissions = permissions

        self.lightingPolicy = LightingPolicySettings.load()
        self.savedColors = SavedColors.load()
        self.macroRecording = MacroRecordingSettings.load()

        var sources: [AnyPublisher<Void, Never>] = [
            coordinator.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            coordinator.store.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            coordinator.watcher.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            permissions.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
        ]
        if let deviceWatcher = coordinator.deviceWatcher {
            sources.append(deviceWatcher.objectWillChange.map { _ in () }.eraseToAnyPublisher())
        }
        sources.append(coordinator.lighting.$lastError
            .dropFirst()
            .map { _ in () }
            .eraseToAnyPublisher())
        changes = Publishers.MergeMany(sources).eraseToAnyPublisher()

        frames = coordinator.lighting.$sentFrame.eraseToAnyPublisher()
    }

    func makeSnapshot() -> EngineSnapshot {
        EngineSnapshot(
            protocolVersion: WindowProtocol.version,
            ackSeq: 0,
            state: EngineRunState(coordinator.state),
            profiles: coordinator.store.profiles,
            savedProfiles: coordinator.store.savedProfiles,
            activeProfileId: coordinator.store.activeProfileId,
            storeLastError: coordinator.store.lastError,
            isReadOnly: coordinator.store.isReadOnly,
            resolvedProfile: coordinator.resolvedProfile,
            editingProfileId: coordinator.editingProfileId,
            appliedProfileId: coordinator.appliedProfileId,
            isAutoSwitched: coordinator.isAutoSwitched,
            activeProfileName: coordinator.activeProfileName,
            autoSwitchEnabled: coordinator.autoSwitchEnabled,
            draft: coordinator.draft,
            draftIsDirty: coordinator.draftIsDirty,
            hasUnsavedWork: coordinator.hasUnsavedWork,
            isAskingAboutDraft: coordinator.isAskingAboutDraft,
            deviceState: WindowDeviceState(coordinator.deviceState),
            deviceName: coordinator.deviceName,
            mapError: coordinator.mapError,
            frontmostAppName: coordinator.watcher.localizedName,
            permissionsAllGranted: permissions.allGranted,
            lightingLastError: coordinator.lighting.lastError,
            lightingPolicy: lightingPolicy,
            macros: coordinator.store.macros,
            macroInterruption: coordinator.store.macroInterruption,
            savedColors: savedColors,
            macroRecording: macroRecording,
            lightingMemory: coordinator.store.lightingMemory
        )
    }

    var isEngineRunning: Bool { coordinator.state.isRunning }
    var resolvedProfileId: UUID? { coordinator.resolvedProfile?.id }

    func startEngine() { coordinator.start() }
    func stopEngine() { coordinator.stop() }
    func toggleEngine() { coordinator.toggle() }

    func setLighting(_ lighting: Profile.Lighting) {
        coordinator.editLighting { $0 = lighting }
    }

    func updateProfile(_ profile: Profile) { coordinator.updateProfile(profile) }

    func editDraft(_ action: Action?, keyName: String, profileId: UUID, layer: BindingLayer) {
        coordinator.editDraft(action, for: keyName, in: profileId, layer: layer)
    }

    func applyDraft() { coordinator.applyDraft() }
    func discardDraft() { coordinator.discardDraft() }
    func discardDraft(forProfile id: UUID) { coordinator.discardDraft(forProfile: id) }
    func selectProfile(_ id: UUID) { coordinator.selectProfile(id: id) }
    func removeProfile(_ id: UUID) { coordinator.removeProfile(id: id) }
    func setDefaultProfile(_ id: UUID) { coordinator.setDefaultProfile(id: id) }
    func resetProfileBindings(_ id: UUID) { coordinator.resetProfileBindings(id: id) }
    func revertProfile(_ id: UUID) { coordinator.revertProfile(id: id) }
    func revertEditingProfile() { coordinator.revertEditingProfile() }
    func reapplyBindings() { coordinator.reapplyBindings() }
    func refreshLighting() { coordinator.refreshLighting() }

    func updateLightingPolicy(_ settings: LightingPolicySettings) {
        lightingPolicy = settings
        settings.save()
        coordinator.updateLightingPolicy(settings)
    }

    func setSavedColors(_ colors: SavedColors) {
        savedColors = colors
        colors.save()
    }

    func setEffectOffMemory(_ effect: Profile.Lighting.Effect, profileID: UUID) {
        coordinator.store.setEffectOffMemory(effect, profileID: profileID)
    }

    func setKeyPaintMemory(_ colors: KeyColors, profileID: UUID) {
        coordinator.store.setKeyPaintMemory(colors, profileID: profileID)
    }

    func setEffectParamsMemory(_ effect: Profile.Lighting.Effect, profileID: UUID) {
        coordinator.store.rememberEffectParams(effect, profileID: profileID)
    }

    func setMacroRecordingSettings(_ settings: MacroRecordingSettings) {
        macroRecording = settings
        settings.save()
    }

    func setAutoSwitch(_ enabled: Bool) {
        guard coordinator.autoSwitchEnabled != enabled else { return }
        coordinator.autoSwitchEnabled = enabled
    }

    func addProfile(_ profile: Profile) { coordinator.store.addProfile(profile) }
    func addImported(_ profile: Profile, named name: String) {
        coordinator.store.addImported(profile, named: name)
    }
    func overwriteImported(_ profile: Profile, named name: String) {
        coordinator.store.overwriteImported(profile, named: name)
    }

    func setAskingAboutDraft(_ asking: Bool) { coordinator.setAskingAboutDraft(asking) }

    func setWindowState(visible: Bool, active: Bool, selectedId: UUID?) {
        coordinator.setWindowSelection(selectedId)
        coordinator.setWindowProcessActive(active)
        coordinator.setWindowVisible(visible)
    }

    func attach(link: WindowLink) {
        coordinator.attachWindowLink(link)
    }

    func refreshPermissions() { permissions.refresh() }

    func quit() {
        guard !isQuitScheduled else { return }
        isQuitScheduled = true
        windowPerformOnMainRunLoop { [weak self] in
            NSApp.terminate(nil)
            self?.isQuitScheduled = false
        }
    }

    func saveEditingProfile() -> Bool { coordinator.saveEditingProfile() }
    func duplicateProfile(_ id: UUID) -> Profile? { coordinator.duplicateProfile(id: id) }
    func factoryBindings() -> [String: Action] { coordinator.factoryBindings() }
    func uniqueName(base: String) -> String { coordinator.store.uniqueName(base: base) }

    func saveMacro(_ macro: Macro) -> Bool { coordinator.saveMacro(macro) }
    func removeMacro(_ id: UUID) -> Bool { coordinator.removeMacro(id: id) }

    func setMacroInterruption(_ value: MacroInterruption) -> Bool {
        coordinator.store.setMacroInterruption(value)
    }
}

extension EngineCoordinator: ModalQuestionHost {
    var questionProfiles: [Profile] { store.profiles }
    var questionStoreIsReadOnly: Bool { store.isReadOnly }
    var questionStoreLastError: String? { store.lastError }
    func questionHasUnsavedChanges(id: UUID) -> Bool { store.hasUnsavedChanges(id: id) }

    func questionChanges(id: UUID) -> [ProfileChange] {
        guard let working = store.profiles.first(where: { $0.id == id }) else { return [] }
        return ProfileChanges.list(working: working,
                                   saved: store.savedProfiles.first { $0.id == id },
                                   memory: store.lightingMemory)
    }
}

private extension EngineRunState {
    init(_ state: EngineCoordinator.State) {
        switch state {
        case .idle: self = .idle
        case .running: self = .running
        case .failed(let reason): self = .failed(reason)
        }
    }
}

private extension WindowDeviceState {
    init(_ state: EngineCoordinator.DeviceState) {
        switch state {
        case .present: self = .present
        case .missing: self = .missing
        case .unknown: self = .unknown
        }
    }
}
