import AppKit
import Combine
import Foundation

@MainActor
final class EngineCoordinator: ObservableObject {
    @Published private(set) var state: State = .idle
    @Published private(set) var lastAction: String?
    @Published private(set) var suppressedCount = 0
    @Published private(set) var wheelWarning: String?

    var warnings: EngineWarnings {
        EngineWarnings(deviceWatchFailed: deviceWatcher?.startFailed ?? false,
                       physicalMonitorFailed: physicalKeyMonitorFailed)
    }

    enum State: Equatable {
        case idle
        case running
        case failed(String)

        var isRunning: Bool { self == .running }

        var isFailed: Bool {
            if case .failed = self { return true }
            return false
        }
    }

    let store: ProfileStore

    let deviceMap: DeviceMap?
    let mapError: String?

    var deviceName: String? { deviceMap?.device.name }

    let deviceWatcher: DeviceWatcher?

    enum DeviceState: Equatable {
        case present
        case missing
        case unknown

        var label: String {
            switch self {
            case .present: return String(localized: "connected")
            case .missing: return String(localized: "not visible")
            case .unknown: return String(localized: "Device map could not be read")
            }
        }
    }

    var deviceState: DeviceState {
        guard let deviceWatcher else { return .unknown }
        return deviceWatcher.isPresent ? .present : .missing
    }

    let watcher = AppActivationWatcher()

    let lighting = LightingController()

    @Published private(set) var appliedProfileId: UUID?

    private var litProfileId: UUID?

    @Published private(set) var editingProfileId: UUID?

    private var isAppActive = NSApplication.shared.isActive
    private var isWindowVisible = false
    private var windowSelectedId: UUID?

    private var isWindowProcessActive = false

    private weak var windowLink: WindowLink?

    private nonisolated(unsafe) var activationObservers: [NSObjectProtocol] = []

    private var choice = ProfileChoice()

    @Published var autoSwitchEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoSwitchEnabled, forKey: Self.autoSwitchKey)
            applyResolvedProfile()
            applyResolvedLighting()
        }
    }

    private static let autoSwitchKey = "autoSwitchEnabled"

    private var engine: RemapEngine?
    @Published private var physicalKeyMonitorFailed = false
    private var engineGeneration: UUID?
    private var sleepObserver: NSObjectProtocol?

    private let policy: LightingPolicy

    private var cancellables: Set<AnyCancellable> = []

    var activeProfileName: String? { resolvedProfile?.name }

    init() {
        Self.migrateWindowLightingMemory()
        store = ProfileStore()

        let stored = UserDefaults.standard.object(forKey: Self.autoSwitchKey) as? Bool
        autoSwitchEnabled = stored ?? true

        do {
            deviceMap = try DeviceMap.load()
            mapError = nil
        } catch {
            deviceMap = nil
            mapError = error.localizedDescription
        }

        lighting.leds = deviceMap?.leds ?? []
        lighting.keyReactionGeometry = deviceMap.map { KeyReactionGeometry(map: $0) } ?? .empty

        let lightingController = lighting
        policy = LightingPolicy(
            settings: LightingPolicySettings.load(),
            onChange: LightingPolicyWiring.onChange(
                lightingController,
                log: { DiagnosticLog.write($0, to: .engine) }))
        policy.start()

        deviceWatcher = deviceMap.map {
            DeviceWatcher(vendorID: $0.device.vendorId, productID: $0.device.productId)
        }

        store.load()

        store.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &cancellables)

        watcher.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &cancellables)

        watcher.updateWindowTitleProfiles(store.profiles)
        store.$profiles
            .sink { [weak self] profiles in
                self?.watcher.updateWindowTitleProfiles(profiles)
            }
            .store(in: &cancellables)

        store.$macros
            .combineLatest(store.$macroInterruption)
            .sink { [weak self] macros, interruption in
                guard let engine = self?.engine else { return }
                EngineActor.enqueue { engine.updateMacros(macros, interruption: interruption) }
            }
            .store(in: &cancellables)

        watcher.onChange = { [weak self] _ in
            guard let self else { return }
            self.choice.contextChanged(appActivated: self.watcher.pendingAppActivation,
                                       titleProfileId: self.titleProfileId)
            self.applyResolvedProfile()
        }
        watcher.onChangeForLighting = { [weak self] _ in self?.applyResolvedLighting() }
        watcher.start()

        for name in [NSApplication.didBecomeActiveNotification,
                     NSApplication.didResignActiveNotification] {
            let token = NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] note in
                let active = note.name == NSApplication.didBecomeActiveNotification
                MainActor.assumeIsolated { self?.setAppActive(active) }
            }
            activationObservers.append(token)
        }

        if let deviceWatcher {
            deviceWatcher.objectWillChange
                .sink { [weak self] in self?.objectWillChange.send() }
                .store(in: &cancellables)
            deviceWatcher.onChange = { [weak self] present in
                self?.handleDevicePresence(present)
            }
            deviceWatcher.start()
            deviceWatcher.$startFailed
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &cancellables)
        }

        applyResolvedLighting()
    }

    private static func migrateWindowLightingMemory() {
        guard let windowDefaults = UserDefaults(suiteName: WindowDefaultsMigration.windowSuiteName)
        else { return }
        let moved = WindowDefaultsMigration.moveLightingMemory(from: windowDefaults, to: .standard)
        if moved > 0 {
            DiagnosticLog.write("вікно: перенесено памʼять підсвітки з домену вікна - \(moved)",
                                to: .engine)
        }
        let settings = WindowDefaultsMigration.moveMacroRecordingSettings(from: windowDefaults,
                                                                         to: .standard)
        if settings > 0 {
            DiagnosticLog.write("вікно: перенесено налаштування запису макросу з домену вікна - \(settings)",
                                to: .engine)
        }
    }

    private var resolver: ProfileResolver {
        choice.resolver(profiles: store.profiles,
                        manualChoiceId: store.activeProfileId,
                        autoSwitchEnabled: autoSwitchEnabled,
                        frontmostBundleId: watcher.bundleId,
                        frontmostBundlePath: watcher.bundlePath,
                        windowProfileId: editingProfileId,
                        frontmostWindowTitle: watcher.windowTitle)
    }

    var resolvedProfile: Profile? { resolver.resolve() }

    private var titleProfileId: UUID? {
        guard let title = watcher.windowTitle else { return nil }
        return resolver.windowBoundProfile(frontmostWindowTitle: title)?.id
    }

    var isAutoSwitched: Bool {
        editingProfileId == nil
            && autoSwitchEnabled && choice.clickedProfileId == nil && resolver.boundProfile != nil
    }

    func setWindowSelection(_ id: UUID?) {
        guard windowSelectedId != id else { return }
        windowSelectedId = id
        updateEditingProfileId()
    }

    func setWindowVisible(_ visible: Bool) {
        guard isWindowVisible != visible else { return }
        isWindowVisible = visible
        updateEditingProfileId()
    }

    private func setAppActive(_ active: Bool) {
        guard isAppActive != active else { return }
        isAppActive = active
        updateEditingProfileId()
    }

    func setWindowProcessActive(_ active: Bool) {
        guard isWindowProcessActive != active else { return }
        isWindowProcessActive = active
        updateEditingProfileId()
    }

    func attachWindowLink(_ link: WindowLink) {
        windowLink = link
    }

    private func updateEditingProfileId() {
        let next = ((isAppActive || isWindowProcessActive) && isWindowVisible)
            ? windowSelectedId
            : nil
        guard next != editingProfileId else { return }
        editingProfileId = next
        if next == nil { choice.focusChanged() }
        applyResolvedProfile()
        applyResolvedLighting()
    }

    deinit {
        for token in activationObservers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func selectProfile(id: UUID) {
        guard let profile = store.profiles.first(where: { $0.id == id }) else { return }

        if choice.click(profile, autoSwitchEnabled: autoSwitchEnabled) == .saved {
            store.selectProfile(id: id)
        }

        apply(profile)
        applyLighting(profile)
    }

    private func handleProfileSwitchRequest(_ id: UUID) {
        guard store.profiles.contains(where: { $0.id == id }) else {
            log("клавіша «Профіль»: профілю \(id) немає - нічого не роблю")
            return
        }
        if ProfileSwitchRoute.route(editingProfileId: editingProfileId) == .askWindow,
           windowLink?.requestProfileSwitch(id) == true {
            return
        }
        selectProfile(id: id)
    }

    func updateProfile(_ profile: Profile) {
        store.updateProfile(profile)
        applyResolvedProfile()
        applyResolvedLighting()
    }

    func removeProfile(id: UUID) {
        guard store.removeProfile(id: id) else { return }
        discardDraft(forProfile: id)
        applyResolvedProfile()
        applyResolvedLighting()
    }

    func setDefaultProfile(id: UUID) {
        store.setDefaultProfile(id: id)
        applyResolvedProfile()
        applyResolvedLighting()
    }

    @discardableResult
    func saveMacro(_ macro: Macro) -> Bool {
        store.saveMacro(macro)
    }

    @discardableResult
    func removeMacro(id: UUID) -> Bool {
        let before = resolvedProfile
        guard store.removeMacro(id: id) else { return false }
        if let draft, case .macro(let macroId, _)? = draft.action, macroId == id {
            editDraft(Action.none, for: draft.keyName, in: draft.profileId,
                      layer: draft.layer)
        }
        if before != resolvedProfile {
            reapplyBindings()
        }
        return true
    }

    @discardableResult
    func duplicateProfile(id: UUID) -> Profile? {
        guard let source = store.profiles.first(where: { $0.id == id }) else { return nil }
        let copy = source.duplicated(named: store.uniqueName(base: String(localized: "\(source.name) copy")))
        guard store.addProfile(copy) else { return nil }
        return copy
    }

    func resetProfileBindings(id: UUID) {
        guard var profile = store.profiles.first(where: { $0.id == id }) else { return }
        profile.keyBindings = factoryBindings()
        profile.hypershiftLayer = [:]
        guard store.updateProfile(profile) else { return }
        discardDraft(forProfile: id)
        reapplyBindings()
    }

    var hasUnsavedWork: Bool {
        guard let id = editingProfileId else { return false }
        if let draft, draft.profileId == id, draftIsDirty { return true }
        return store.hasUnsavedChanges(id: id)
    }

    var hasAnyUnsavedWork: Bool {
        (draft != nil && draftIsDirty) || !store.unsavedProfileIds.isEmpty
    }

    @discardableResult
    func saveEditingProfile() -> Bool {
        guard let id = editingProfileId else { return false }
        if draft?.profileId == id { applyDraft() }
        let saved = store.saveProfile(id: id)
        reapplyBindings()
        refreshLighting()
        return saved
    }

    func revertEditingProfile() {
        guard let id = editingProfileId else { return }
        if draft?.profileId == id { discardDraft() }
        store.revertProfile(id: id)
        applyResolvedProfile()
        applyResolvedLighting()
    }

    func revertProfile(id: UUID) {
        discardDraft(forProfile: id)
        store.revertProfile(id: id)
        applyResolvedProfile()
        applyResolvedLighting()
    }

    @discardableResult
    func saveAllUnsaved() -> Bool {
        if draft != nil { applyDraft() }
        return store.saveAllProfiles()
    }

    @Published private(set) var draft: BindingDraft?

    @Published private(set) var isAskingAboutDraft = false

    func setAskingAboutDraft(_ asking: Bool) {
        isAskingAboutDraft = asking
    }

    var hasPendingDraft: Bool { draft != nil }

    var draftIsDirty: Bool {
        guard let draft,
              let profile = store.profiles.first(where: { $0.id == draft.profileId }) else {
            return false
        }
        return draft.isDirty(comparedTo: profile.bindings(in: draft.layer)[draft.keyName])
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
    }

    func applyDraft() {
        guard !store.isReadOnly else { return }
        guard let draft else { return }
        guard var profile = store.profiles.first(where: { $0.id == draft.profileId }) else {
            discardDraft()
            return
        }
        profile.setBinding(draft.action, for: draft.keyName, in: draft.layer)
        store.updateProfile(profile)
        self.draft = nil
        if profile.id == resolvedProfile?.id { reapplyBindings() }
    }

    func discardDraft() {
        draft = nil
    }

    func discardDraft(forProfile id: UUID) {
        guard draft?.profileId == id else { return }
        discardDraft()
    }

    func reapplyBindings() {
        appliedProfileId = nil
        applyResolvedProfile()
    }

    func factoryBindings() -> [String: Action] {
        guard let map = deviceMap else { return [:] }
        return KeyAssignment.factoryBindings(map)
    }

    private func applyResolvedProfile() {
        guard let profile = resolvedProfile else { return }
        apply(profile)
    }

    private func applyResolvedLighting() {
        guard let profile = resolvedProfile else { return }
        applyLighting(profile)
    }

    private func applyLighting(_ profile: Profile) {
        guard profile.id != litProfileId else { return }
        litProfileId = profile.id
        lighting.apply(profile.lighting)
    }

    func refreshLighting() {
        guard let profile = resolvedProfile else { return }
        litProfileId = nil
        applyLighting(profile)
    }

    func updateLightingPolicy(_ settings: LightingPolicySettings) {
        policy.update(settings: settings)
    }

    func editLighting(_ change: (inout Profile.Lighting) -> Void) {
        guard var profile = resolvedProfile else { return }
        change(&profile.lighting)
        guard store.updateProfile(profile) else { return }
        litProfileId = nil
        applyLighting(profile)
    }

    private func apply(_ profile: Profile) {
        guard profile.id != appliedProfileId else { return }
        appliedProfileId = profile.id
        if let engine {
            let bindings = profile.keyBindings
            let layer = profile.hypershiftLayer
            EngineActor.enqueue { engine.updateBindings(bindings, hypershiftLayer: layer) }
        }
        logProfileSwitch("профіль → \(profile.name)"
            + (isAutoSwitched ? " (за застосунком)" : " (ручний/дефолтний)")
            + (engine == nil ? ", движок зупинено" : ""))
    }

    func start() {
        guard !state.isRunning else { return }

        watcher.setWindowTitleWatchSuspended(false)

        let status = Permissions.currentStatus()
        guard status.allGranted else {
            fail(status.missingMessage)
            return
        }

        guard let profile = resolvedProfile else {
            fail(String(localized: "There is no profile, so there is nothing to apply."))
            return
        }

        guard let map = deviceMap else {
            fail(mapError ?? String(localized: "device-map.json could not be read."))
            return
        }
        let engineMap = EngineDeviceMap(map)
        let generation = UUID()
        engineGeneration = generation
        let onStatus: @MainActor @Sendable (EngineStatus) -> Void = { [weak self] status in
            guard let self, self.engineGeneration == generation else { return }
            self.receive(status)
        }
        let onTearDown: @MainActor @Sendable (TapRecoveryPolicy.TearDownReason) -> Void = { [weak self] reason in
            guard let self, self.engineGeneration == generation else { return }
            self.engineTornDown(reason)
        }
        let onProfileSwitch: @MainActor @Sendable (UUID) -> Void = { [weak self] id in
            guard let self, self.engineGeneration == generation else { return }
            self.handleProfileSwitchRequest(id)
        }
        let bindings = profile.keyBindings
        let layer = profile.hypershiftLayer
        let macros = store.macros
        let interruption = store.macroInterruption
        lighting.haltRenderer(sendingFallback: false)
        let keyPresses = lighting.keyPresses
        do {
            let (engine, initial) = try EngineActor.performAndWait {
                let engine = try RemapEngine(map: engineMap, bindings: bindings,
                                             hypershiftLayer: layer, keyPresses: keyPresses)
                engine.onStatus = onStatus
                engine.onTapTearDown = onTearDown
                engine.onProfileSwitch = onProfileSwitch
                engine.updateMacros(macros, interruption: interruption)
                engine.start()
                return (engine, engine.status)
            }
            if let error = initial.lastError {
                engineGeneration = nil
                fail(error)
                lighting.resumeRenderer()
                return
            }
            self.engine = engine
            receive(initial)
            sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.willSleepNotification, object: nil, queue: .main,
                using: Self.sleepHandler(engine))
            appliedProfileId = profile.id
            state = .running
            log("движок запущено, профіль \(profile.name)"
                + (initial.wheelSeized ? "" : ", колесо не захоплене"))
        } catch {
            engineGeneration = nil
            fail(error.localizedDescription)
        }
        lighting.resumeRenderer()
    }

    private nonisolated static func sleepHandler(_ engine: RemapEngine) -> @Sendable (Notification) -> Void {
        { _ in EngineActor.performAndWait { engine.handleSystemSleep() } }
    }

    func stop() {
        halt()
        state = .idle
        wheelWarning = nil
        log("движок зупинено")
        lighting.resumeRenderer()
    }

    func engineTornDown(_ reason: TapRecoveryPolicy.TearDownReason) {
        guard state.isRunning else { return }
        let message: String
        switch reason {
        case .permissionLost:
            message = Permissions.currentStatus().missingMessage
        case .rearmBudgetExhausted:
            message = Self.rearmBudgetMessage
        }
        halt()
        state = .failed(message)
        wheelWarning = nil
        log(reason == .permissionLost
            ? "дозвіл втрачено - tap знято: \(message)"
            : "tap гасне раз у раз - tap знято: \(message)")
        lighting.resumeRenderer()
    }

    func stopEngineIfPermissionLost() {
        guard state.isRunning, !Permissions.currentStatus().allGranted else { return }
        engineTornDown(.permissionLost)
    }

    private func halt() {
        watcher.setWindowTitleWatchSuspended(true)
        lighting.haltRenderer(sendingFallback: false)
        engineGeneration = nil
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
            self.sleepObserver = nil
        }
        if let engine {
            let final = EngineActor.performAndWait { engine.stop(); return engine.status }
            suppressedCount = final.suppressedCount
            lastAction = final.lastActionDescription
        }
        engine = nil
        physicalKeyMonitorFailed = false
        appliedProfileId = nil
    }

    private static let rearmBudgetMessage = String(localized: "The event tap keeps turning off. To avoid taking over system input, remapping has been stopped. Restart the app.")

    private func log(_ message: String) {
        DiagnosticLog.write(message, to: .engine)
    }

    private func logProfileSwitch(_ message: String) {
        DiagnosticLog.write(message, to: .activation)
    }

    private func fail(_ reason: String) {
        state = .failed(reason)
        log("старт не вдався: \(reason)")
    }

    #if DEBUG
    func scheduleTapDisableForTesting() {
        if let engine { EngineActor.enqueue { engine.scheduleTapDisableForTesting() } }
    }
    #endif

    func toggle() {
        state.isRunning ? stop() : start()
    }

    private var didAutoStart = false

    func autoStart(permissionsGranted: Bool) {
        guard !didAutoStart, permissionsGranted, !state.isRunning else { return }
        didAutoStart = true
        start()
    }

    private func handleDevicePresence(_ present: Bool) {
        guard present else {
            if let engine { EngineActor.enqueue { engine.deviceDisconnected() } }
            let rendererWasDrawing = lighting.isRendererRunning
            lighting.haltRenderer(sendingFallback: false)
            wheelWarning = nil
            if rendererWasDrawing {
                log("renderer зупинено: пристрій зник")
            }
            log("пристрій зник, захват відпущено")
            return
        }
        handleDeviceReconnected()
    }

    func handleDeviceReconnected() {
        log("пристрій перепідключено")
        lighting.haltRenderer(sendingFallback: false)
        guard state.isRunning else {
            refreshLighting()
            return
        }
        if let engine { receive(EngineActor.performAndWait { engine.deviceReconnected() }) }

        refreshLighting()
    }

    private func receive(_ status: EngineStatus) {
        if suppressedCount != status.suppressedCount { suppressedCount = status.suppressedCount }
        if lastAction != status.lastActionDescription { lastAction = status.lastActionDescription }
        if physicalKeyMonitorFailed != status.physicalKeyMonitorFailed {
            physicalKeyMonitorFailed = status.physicalKeyMonitorFailed
        }
        if wheelWarning != status.wheelError { wheelWarning = status.wheelError }
        if let error = status.lastError, state != .failed(error) {
            state = .failed(error)
            log("движок повідомив помилку: \(error)")
        }
    }
}
