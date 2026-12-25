import AppKit
import Combine
import Foundation

@MainActor
final class WindowModel: ObservableObject {
    @Published private(set) var state: EngineRunState = .idle
    @Published private(set) var resolvedProfile: Profile?
    @Published private(set) var editingProfileId: UUID?
    @Published private(set) var appliedProfileId: UUID?
    @Published private(set) var isAutoSwitched = false
    @Published private(set) var activeProfileName: String?

    @Published var autoSwitchEnabled = false {
        didSet {
            guard !isApplyingSnapshot, oldValue != autoSwitchEnabled else { return }
            send(.setAutoSwitch(autoSwitchEnabled))
        }
    }

    @Published private(set) var draft: BindingDraft?
    @Published private(set) var draftIsDirty = false
    @Published private(set) var hasUnsavedWork = false
    @Published private(set) var isAskingAboutDraft = false

    @Published var editingLayer: BindingLayer = .normal

    @Published private(set) var deviceState: WindowDeviceState = .unknown
    @Published private(set) var deviceName: String?
    @Published private(set) var mapError: String?
    @Published private(set) var permissionsAllGranted = false

    @Published private(set) var lightingPolicy = LightingPolicySettings.default

    @Published private(set) var savedColors = SavedColors()

    var lightingMemory: LightingMemoryLayers { store.lightingMemory }

    @Published private(set) var lightingLastError: String?

    let deviceMap: DeviceMap?

    let store: WindowProfileStore
    let lighting: WindowLighting
    let watcher: WindowWatcher

    var hasSnapshot: Bool { receivedSnapshot }

    var onDisconnect: ((WindowDisconnectReason) -> Void)?

    var onFirstSnapshot: (() -> Void)?

    private let channel: WindowChannel<EngineToWindow, WindowToEngine>
    private let requestTimeout: TimeInterval
    private let localMapError: String?

    private var lastSentSeq: UInt64 = 0

    private var receivedSnapshot = false
    private var isApplyingSnapshot = false
    private var didConnect = false

    private var appliedRevision: UInt64 = 0

    private var nextRequestId: UInt64 = 0
    private var pendingRequestId: UInt64?
    private var pendingReply: WindowReply?
    private var isWaitingForReply = false
    private let syncDecoder = JSONDecoder()

    private var windowVisible = false
    private var windowActive = NSApplication.shared.isActive
    private var windowSelectedId: UUID?

    private nonisolated(unsafe) var activationObservers: [NSObjectProtocol] = []
    private var cancellables: Set<AnyCancellable> = []

    init(fd: Int32, requestTimeout: TimeInterval = Timings.windowRequestTimeout) {
        self.requestTimeout = requestTimeout
        self.store = WindowProfileStore()
        self.lighting = WindowLighting()
        self.watcher = WindowWatcher()

        do {
            deviceMap = try DeviceMap.load()
            localMapError = nil
        } catch {
            deviceMap = nil
            localMapError = error.localizedDescription
        }
        mapError = localMapError

        channel = WindowChannel(fd: fd)
        store.owner = self

        channel.onMessage = { [weak self] message in
            self?.handle(message)
        }
        channel.onDisconnect = { [weak self] reason in
            self?.handleDisconnect(reason)
        }

        for source in [store.objectWillChange,
                       watcher.objectWillChange] {
            source
                .sink { [weak self] in self?.objectWillChange.send() }
                .store(in: &cancellables)
        }

        for name in [NSApplication.didBecomeActiveNotification,
                     NSApplication.didResignActiveNotification] {
            let token = NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] note in
                let active = note.name == NSApplication.didBecomeActiveNotification
                MainActor.assumeIsolated { self?.setWindowActive(active) }
            }
            activationObservers.append(token)
        }
    }

    deinit {
        for token in activationObservers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func connect() {
        guard !didConnect else { return }
        didConnect = true
        channel.start()
        channel.send(.hello(protocolVersion: WindowProtocol.version))
    }

    private func handle(_ message: EngineToWindow) {
        switch message {
        case .snapshot(let snapshot):
            apply(snapshot)
        case .frame(let frame):
            lighting.sentFrame = frame
        case .reply(let id, let reply):
            guard id == pendingRequestId else { return }
            pendingReply = reply
        case .activate:
            NSApp.activate()
        case .requestProfileSwitch(let id):
            profileSwitchHandler?(id)
        }
    }

    private func apply(_ snapshot: EngineSnapshot) {
        guard snapshot.revision >= appliedRevision else { return }
        appliedRevision = snapshot.revision

        let includesWorkingState = snapshot.ackSeq >= lastSentSeq

        isApplyingSnapshot = true
        defer { isApplyingSnapshot = false }

        store.apply(snapshot: snapshot, includingWorkingState: includesWorkingState)
        if includesWorkingState {
            resolvedProfile = snapshot.resolvedProfile
            draft = snapshot.draft
        }
        state = snapshot.state
        editingProfileId = snapshot.editingProfileId
        appliedProfileId = snapshot.appliedProfileId
        isAutoSwitched = snapshot.isAutoSwitched
        activeProfileName = snapshot.activeProfileName
        autoSwitchEnabled = snapshot.autoSwitchEnabled
        if includesWorkingState {
            draftIsDirty = snapshot.draftIsDirty
            hasUnsavedWork = snapshot.hasUnsavedWork
        } else {
            draftIsDirty = draftIsDirty || snapshot.draftIsDirty
            hasUnsavedWork = hasUnsavedWork || snapshot.hasUnsavedWork
        }
        isAskingAboutDraft = snapshot.isAskingAboutDraft
        deviceState = snapshot.deviceState
        deviceName = snapshot.deviceName
        mapError = localMapError ?? snapshot.mapError
        watcher.localizedName = snapshot.frontmostAppName
        permissionsAllGranted = snapshot.permissionsAllGranted
        lightingPolicy = snapshot.lightingPolicy
        savedColors = snapshot.savedColors
        lightingLastError = snapshot.lightingLastError
        macroInterruption = snapshot.macroInterruption
        macroRecording = snapshot.macroRecording

        guard !receivedSnapshot else { return }
        receivedSnapshot = true
        onFirstSnapshot?()
    }

    private func handleDisconnect(_ reason: WindowDisconnectReason) {
        lighting.sentFrame = nil
        onDisconnect?(reason)
    }

    func setWindowVisible(_ visible: Bool) {
        guard windowVisible != visible else { return }
        windowVisible = visible
        sendWindowState()
    }

    func setWindowSelection(_ id: UUID?) {
        guard windowSelectedId != id else { return }
        windowSelectedId = id
        sendWindowState()
    }

    private func setWindowActive(_ active: Bool) {
        guard windowActive != active else { return }
        windowActive = active
        sendWindowState()
    }

    private func sendWindowState() {
        send(.setWindowState(visible: windowVisible,
                             active: windowActive,
                             selectedId: windowSelectedId))
    }

    func editLighting(_ change: (inout Profile.Lighting) -> Void) {
        guard !store.isReadOnly else { return }
        guard var profile = resolvedProfile else { return }
        change(&profile.lighting)
        resolvedProfile = profile
        store.replace(profile)
        hasUnsavedWork = true
        send(.setLighting(profileId: profile.id, lighting: profile.lighting, seq: nextSeq()))
    }

    var commitFieldDrafts: (() -> Void)?

    var profileSwitchHandler: (@MainActor (UUID) -> Void)?

    func updateProfile(_ profile: Profile) {
        guard !store.isReadOnly else { return }
        store.replace(profile)
        if resolvedProfile?.id == profile.id { resolvedProfile = profile }
        hasUnsavedWork = true
        send(.updateProfile(profile, seq: nextSeq()))
    }

    @Published private(set) var macroInterruption: MacroInterruption = .default

    @Published private(set) var macroRecording = MacroRecordingSettings()

    struct MacroDraft: Equatable {
        var id: UUID
        var name: String
        var steps: [MacroStep]
        var original: Macro?

        var isDirty: Bool {
            guard let original else { return true }
            return original.name != name || original.steps != steps
        }

        var macro: Macro { Macro(id: id, name: name, steps: steps) }
    }

    @Published private(set) var macroDraft: MacroDraft?
    @Published private(set) var macroCanUndo = false
    @Published private(set) var macroCanRedo = false
    @Published var macroSelection = IndexSet()
    @Published var macroQuery = ""
    private var macroHistory = MacroUndoHistory()

    var macroRecorderCancel: (() -> Void)?

    func saveMacro(_ macro: Macro) -> Bool {
        request(.saveMacro(macro))?.savedValue ?? false
    }

    func removeMacro(id: UUID) -> Bool {
        request(.removeMacro(id))?.savedValue ?? false
    }

    func setMacroRecording(_ settings: MacroRecordingSettings) {
        perform(.setMacroRecordingSettings(settings))
    }

    @discardableResult
    func setMacroInterruptionEnabled(_ enabled: Bool) -> Bool {
        request(.setMacroInterruption(MacroInterruption(enabled: enabled, mode: .any)))?
            .savedValue ?? false
    }

    func beginNewMacroEditor() {
        macroDraft = MacroDraft(
            id: UUID(),
            name: MacroLibrary.uniqueName(base: "Macros", existing: store.macros),
            steps: [],
            original: nil)
        resetMacroHistory()
    }

    func openMacro(id: UUID) {
        guard let macro = store.macros.first(where: { $0.id == id }) else { return }
        macroDraft = MacroDraft(id: macro.id, name: macro.name,
                                steps: macro.steps, original: macro)
        resetMacroHistory()
    }

    func discardMacroDraft() {
        guard let draft = macroDraft else { return }
        if let original = draft.original {
            macroDraft = MacroDraft(id: original.id, name: original.name,
                                    steps: original.steps, original: original)
        } else {
            macroDraft = nil
        }
        resetMacroHistory()
    }

    func setMacroDraftName(_ name: String) {
        guard var draft = macroDraft, draft.name != name else { return }
        draft.name = name
        macroDraft = draft
    }

    var macroDraftNameError: String? {
        guard let draft = macroDraft else { return nil }
        let trimmed = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return String(localized: "Name is empty") }
        if !MacroLibrary.canRename(draft.id, to: trimmed, in: store.macros) {
            return String(localized: "A macro with this name already exists")
        }
        return nil
    }

    @discardableResult
    func saveMacroDraft() -> Bool {
        guard var draft = macroDraft else { return false }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard MacroLibrary.canRename(draft.id, to: name, in: store.macros) else {
            return false
        }
        if draft.name != name {
            draft.name = name
            macroDraft = draft
        }
        let macro = draft.macro
        guard saveMacro(macro) else { return false }
        draft.original = macro
        macroDraft = draft
        return true
    }

    @discardableResult
    func duplicateMacro(id: UUID) -> UUID? {
        guard let source = store.macros.first(where: { $0.id == id }) else { return nil }
        let copy = Macro(id: UUID(),
                         name: MacroLibrary.uniqueName(base: source.name,
                                                       existing: store.macros),
                         steps: source.steps)
        return saveMacro(copy) ? copy.id : nil
    }

    @discardableResult
    func deleteMacro(id: UUID) -> Bool {
        guard removeMacro(id: id) else { return false }
        if macroDraft?.id == id {
            macroDraft = nil
            resetMacroHistory()
        }
        return true
    }

    func insertMacroSteps(_ new: [MacroStep]) {
        guard let draft = macroDraft else { return }
        let index = MacroEditing.insertionIndex(selection: macroSelection,
                                                count: draft.steps.count)
        let steps = MacroEditing.inserting(new, at: index, into: draft.steps)
        applyMacroSteps(steps,
                        selection: IndexSet(integersIn: index..<(index + new.count)))
    }

    func removeMacroSteps(_ indices: IndexSet) {
        guard let draft = macroDraft else { return }
        applyMacroSteps(MacroEditing.removing(indices, from: draft.steps), selection: [])
    }

    func duplicateMacroSteps(_ indices: IndexSet) {
        guard let draft = macroDraft else { return }
        let result = MacroEditing.duplicating(indices, in: draft.steps)
        applyMacroSteps(result.steps, selection: result.selection)
    }

    func moveMacroSteps(_ indices: IndexSet, to destination: Int) {
        guard let draft = macroDraft else { return }
        applyMacroSteps(MacroEditing.moving(indices, to: destination, in: draft.steps),
                        selection: [])
    }

    func setMacroDelay(at index: Int, ms: Int) {
        guard let draft = macroDraft else { return }
        applyMacroSteps(MacroEditing.settingDelay(at: index, ms: ms, in: draft.steps),
                        selection: macroSelection)
    }

    func setMacroRandomDelay(at index: Int, minMs: Int, maxMs: Int) {
        guard let draft = macroDraft else { return }
        applyMacroSteps(MacroEditing.settingRandomDelay(at: index, minMs: minMs,
                                                       maxMs: maxMs, in: draft.steps),
                        selection: macroSelection)
    }

    func undoMacroEdit() {
        guard var draft = macroDraft,
              let previous = macroHistory.undo(current: draft.steps) else { return }
        draft.steps = previous
        macroDraft = draft
        macroSelection = []
        refreshMacroHistory()
    }

    func redoMacroEdit() {
        guard var draft = macroDraft,
              let next = macroHistory.redo(current: draft.steps) else { return }
        draft.steps = next
        macroDraft = draft
        macroSelection = []
        refreshMacroHistory()
    }

    private var isMacroRecordingGroup = false
    private var macroRecordingGroupRecorded = false

    func beginMacroRecordingGroup() {
        isMacroRecordingGroup = true
        macroRecordingGroupRecorded = false
    }

    func endMacroRecordingGroup() {
        isMacroRecordingGroup = false
        macroRecordingGroupRecorded = false
    }

    private func applyMacroSteps(_ steps: [MacroStep], selection: IndexSet) {
        guard var draft = macroDraft else { return }
        if draft.steps != steps {
            if !(isMacroRecordingGroup && macroRecordingGroupRecorded) {
                macroHistory.record(draft.steps)
            }
            if isMacroRecordingGroup { macroRecordingGroupRecorded = true }
            draft.steps = steps
            macroDraft = draft
        }
        macroSelection = selection
        refreshMacroHistory()
    }

    private func resetMacroHistory() {
        macroHistory = MacroUndoHistory()
        macroSelection = []
        refreshMacroHistory()
    }

    private func refreshMacroHistory() {
        macroCanUndo = macroHistory.canUndo
        macroCanRedo = macroHistory.canRedo
    }

    func selectProfile(id: UUID) { perform(.selectProfile(id)) }
    func removeProfile(id: UUID) { perform(.removeProfile(id)) }
    func setDefaultProfile(id: UUID) { send(.setDefaultProfile(id)) }
    func resetProfileBindings(id: UUID) { send(.resetProfileBindings(id)) }
    func revertProfile(id: UUID) { perform(.revertProfile(id)) }
    func revertEditingProfile() { perform(.revertEditingProfile) }
    func reapplyBindings() { send(.reapplyBindings) }
    func refreshLighting() { send(.refreshLighting) }

    func updateLightingPolicy(_ settings: LightingPolicySettings) {
        perform(.updateLightingPolicy(settings))
    }

    func addSavedColor(_ color: RGB) {
        var updated = savedColors
        guard updated.add(color) else { return }
        perform(.setSavedColors(updated))
    }

    func removeSavedColor(at index: Int) {
        var updated = savedColors
        updated.remove(at: index)
        guard updated != savedColors else { return }
        perform(.setSavedColors(updated))
    }

    func rememberEffectBeforeOff(_ effect: Profile.Lighting.Effect, profileID: UUID) {
        guard effect != .off else { return }
        perform(.setEffectOffMemory(profileID: profileID, effect: effect))
    }

    func rememberKeyPaint(_ colors: KeyColors, profileID: UUID) {
        perform(.setKeyPaintMemory(profileID: profileID, colors: colors))
    }

    func rememberEffectParams(_ effect: Profile.Lighting.Effect, profileID: UUID) {
        perform(.setEffectParamsMemory(profileID: profileID, effect: effect))
    }

    func editDraft(_ action: Action?, for keyName: String, in profileId: UUID,
                   layer: BindingLayer = .normal) {
        guard !store.isReadOnly else { return }
        if var existing = draft, existing.profileId == profileId,
           existing.keyName == keyName, existing.layer == layer {
            existing.set(action)
            draft = existing
        } else {
            draft = BindingDraft(profileId: profileId, keyName: keyName,
                                 layer: layer, action: action)
        }
        draftIsDirty = true
        hasUnsavedWork = true
        send(.editDraft(action, keyName: keyName, profileId: profileId,
                        layer: layer, seq: nextSeq()))
    }

    func applyDraft() { perform(.applyDraft) }
    func discardDraft() { perform(.discardDraft) }
    func discardDraft(forProfile id: UUID) { perform(.discardDraftForProfile(id)) }
    func setAskingAboutDraft(_ asking: Bool) { perform(.setAskingAboutDraft(asking)) }

    func start() { sendCommand(.startEngine) }

    var hasPendingDraft: Bool { draft != nil }

    func stop() { send(.stopEngine) }
    func toggle() { send(.toggleEngine) }

    func refreshPermissions() { send(.refreshPermissions) }

    func beginRecordingPause() { send(.beginRecordingPause) }
    func endRecordingPause() { send(.endRecordingPause) }

    func quit() {
        guard confirmMacroChange() else { return }
        send(.quit)
    }

    @discardableResult
    func saveEditingProfile() -> Bool {
        commitFieldDrafts?()
        return request(.saveEditingProfile)?.savedValue ?? false
    }

    func duplicateProfile(id: UUID) -> Profile? {
        request(.duplicateProfile(id))?.duplicatedValue
    }

    func factoryBindings() -> [String: Action] {
        request(.factoryBindings)?.factoryBindingsValue ?? [:]
    }

    fileprivate func uniqueNameSynchronously(base: String) -> String {
        request(.uniqueName(base: base))?.uniqueNameValue ?? base
    }

    private func nextSeq() -> UInt64 {
        lastSentSeq += 1
        return lastSentSeq
    }

    private func send(_ message: WindowToEngine) {
        sendCommand(message)
    }

    private func perform(_ request: WindowRequest) {
        _ = self.request(request)
    }

    fileprivate func sendCommand(_ message: WindowToEngine) {
        guard didConnect else { return }
        channel.send(message)
    }

    fileprivate func performFromStore(_ request: WindowRequest) {
        guard didConnect else { return }
        _ = self.request(request)
    }

    @discardableResult
    func flushAndClose(limit: TimeInterval = Timings.windowExitFlushLimit) -> Bool {
        guard channel.isOpen else { return false }
        let flushed = channel.flushSynchronously(limit: limit)
        channel.close()
        return flushed
    }

    private func request(_ request: WindowRequest) -> WindowReply? {
        precondition(!isWaitingForReply, "вкладений синхронний запит до движка")
        guard didConnect, channel.isOpen else { return nil }

        let id = nextRequestId
        nextRequestId += 1
        pendingRequestId = id
        pendingReply = nil
        isWaitingForReply = true
        defer {
            pendingRequestId = nil
            pendingReply = nil
            isWaitingForReply = false
        }

        let parser = channel.beginSynchronousRead()
        channel.send(.request(id: id, request))
        guard channel.isOpen else {
            channel.finishSynchronousRead(parser: parser)
            return nil
        }
        return waitForReply(id: id, parser: parser)
    }

    private func waitForReply(id: UInt64, parser initial: WindowFrameParser) -> WindowReply? {
        let deadline = ProcessInfo.processInfo.systemUptime + requestTimeout
        var parser = initial
        var disconnect: WindowDisconnectReason?
        var reply: WindowReply?
        var deferred: [EngineToWindow] = []
        var snapshotBeforeReply: EngineSnapshot?

        waiting: while reply == nil {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { break waiting }

            switch channel.readSynchronously(parser: &parser, timeout: remaining) {
            case .data(let frames):
                for data in frames {
                    guard let message = decodeSynchronously(data) else {
                        disconnect = .badFrame
                        break waiting
                    }
                    if case .reply(let replyId, let value) = message, replyId == id {
                        if let snapshot = snapshotBeforeReply {
                            if case .snapshot = deferred.last { deferred.removeLast() }
                            apply(snapshot)
                        }
                        reply = value
                    } else {
                        if case .snapshot(let snapshot) = message {
                            snapshotBeforeReply = snapshot
                        } else {
                            snapshotBeforeReply = nil
                        }
                        deferred.append(message)
                    }
                }
            case .timeout:
                break waiting
            case .disconnected(let reason):
                disconnect = reason
                break waiting
            }
        }

        if reply == nil && disconnect == nil {
            disconnect = .requestTimeout
        }
        if disconnect == nil {
            for message in deferred {
                windowHopToMain { [weak self] in self?.handle(message) }
            }
        }
        channel.finishSynchronousRead(parser: parser, disconnect: disconnect)
        return reply
    }

    private func decodeSynchronously(_ data: Data) -> EngineToWindow? {
        try? syncDecoder.decode(EngineToWindow.self, from: data)
    }
}

@MainActor
final class WindowProfileStore: ObservableObject {
    @Published private(set) var profiles: [Profile] = []
    @Published private(set) var savedProfiles: [Profile] = []
    @Published private(set) var activeProfileId: UUID?
    @Published private(set) var lastError: String?
    @Published private(set) var isReadOnly = false

    @Published private(set) var lightingMemory = LightingMemoryLayers()

    @Published private(set) var macros: [Macro] = []

    weak var owner: WindowModel?

    func hasUnsavedChanges(id: UUID) -> Bool {
        guard let working = profiles.first(where: { $0.id == id }) else { return false }
        guard let saved = savedProfiles.first(where: { $0.id == id }) else { return true }
        return working != saved || lightingMemory.isDirty(id)
    }

    var unsavedProfileIds: Set<UUID> {
        Set(profiles.filter { hasUnsavedChanges(id: $0.id) }.map(\.id))
    }

    func profile(named name: String) -> Profile? {
        profiles.first { $0.name == name }
    }

    func uniqueName(base: String) -> String {
        owner?.uniqueNameSynchronously(base: base) ?? base
    }

    func addProfile(_ profile: Profile) {
        owner?.performFromStore(.addProfile(profile))
    }

    func addImported(_ profile: Profile, named name: String) {
        owner?.performFromStore(.addImported(profile, named: name))
    }

    func overwriteImported(_ profile: Profile, named name: String) {
        owner?.performFromStore(.overwriteImported(profile, named: name))
    }

    func apply(snapshot: EngineSnapshot, includingWorkingState: Bool) {
        if includingWorkingState {
            profiles = snapshot.profiles
        }
        savedProfiles = snapshot.savedProfiles
        activeProfileId = snapshot.activeProfileId
        lastError = snapshot.storeLastError
        isReadOnly = snapshot.isReadOnly
        macros = snapshot.macros
        lightingMemory = snapshot.lightingMemory
    }

    func replace(_ profile: Profile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
    }
}

@MainActor
final class WindowLighting: ObservableObject {
    @Published fileprivate(set) var sentFrame: Frame?
}

@MainActor
final class WindowWatcher: ObservableObject {
    @Published fileprivate(set) var localizedName: String?
}

extension WindowModel: ModalQuestionHost {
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
