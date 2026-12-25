import Combine
import Foundation

@MainActor
protocol WindowLinkHost: AnyObject {
    var changes: AnyPublisher<Void, Never> { get }
    var frames: AnyPublisher<Frame?, Never> { get }

    func makeSnapshot() -> EngineSnapshot

    var isEngineRunning: Bool { get }
    var resolvedProfileId: UUID? { get }

    func startEngine()
    func stopEngine()
    func toggleEngine()
    func setLighting(_ lighting: Profile.Lighting)
    func updateProfile(_ profile: Profile)
    func editDraft(_ action: Action?, keyName: String, profileId: UUID, layer: BindingLayer)
    func applyDraft()
    func discardDraft()
    func discardDraft(forProfile id: UUID)
    func selectProfile(_ id: UUID)
    func removeProfile(_ id: UUID)
    func setDefaultProfile(_ id: UUID)
    func resetProfileBindings(_ id: UUID)
    func revertProfile(_ id: UUID)
    func revertEditingProfile()
    func reapplyBindings()
    func refreshLighting()
    func updateLightingPolicy(_ settings: LightingPolicySettings)
    func setAutoSwitch(_ enabled: Bool)
    func addProfile(_ profile: Profile)
    func addImported(_ profile: Profile, named name: String)
    func overwriteImported(_ profile: Profile, named name: String)
    func setAskingAboutDraft(_ asking: Bool)
    func setWindowState(visible: Bool, active: Bool, selectedId: UUID?)
    func refreshPermissions()
    func quit()
    func saveEditingProfile() -> Bool
    func duplicateProfile(_ id: UUID) -> Profile?
    func factoryBindings() -> [String: Action]
    func uniqueName(base: String) -> String

    func attach(link: WindowLink)

    func saveMacro(_ macro: Macro) -> Bool
    func removeMacro(_ id: UUID) -> Bool

    func setMacroInterruption(_ value: MacroInterruption) -> Bool

    func setSavedColors(_ colors: SavedColors)

    func setEffectOffMemory(_ effect: Profile.Lighting.Effect, profileID: UUID)
    func setKeyPaintMemory(_ colors: KeyColors, profileID: UUID)

    func setEffectParamsMemory(_ effect: Profile.Lighting.Effect, profileID: UUID)

    func setMacroRecordingSettings(_ settings: MacroRecordingSettings)
}

extension WindowLinkHost {
    func attach(link: WindowLink) {}

    func saveMacro(_ macro: Macro) -> Bool { false }
    func removeMacro(_ id: UUID) -> Bool { false }

    func setMacroInterruption(_ value: MacroInterruption) -> Bool { false }

    func setSavedColors(_ colors: SavedColors) {}

    func setEffectOffMemory(_ effect: Profile.Lighting.Effect, profileID: UUID) {}
    func setKeyPaintMemory(_ colors: KeyColors, profileID: UUID) {}
    func setEffectParamsMemory(_ effect: Profile.Lighting.Effect, profileID: UUID) {}

    func setMacroRecordingSettings(_ settings: MacroRecordingSettings) {}
}

@MainActor
final class WindowLink {
    private let host: WindowLinkHost
    private let channel: WindowChannel<WindowToEngine, EngineToWindow>

    private var handshaken = false
    private var maxSeq: UInt64 = 0
    private var revision: UInt64 = 0
    private var snapshotScheduled = false
    private var handledDisconnect = false

    private var changeCancellable: AnyCancellable?
    private var frameCancellable: AnyCancellable?

    private var hasLease = false
    private var stoppedForLease = false

    var onDisconnect: ((WindowDisconnectReason) -> Void)?

    var isConnected: Bool { handshaken && channel.isOpen }
    var hasRecordingLease: Bool { hasLease }

    init(fd: Int32,
         host: WindowLinkHost,
         outboxLimit: Int = Timings.windowOutboxLimit) {
        self.host = host
        self.channel = WindowChannel(fd: fd, outboxLimit: outboxLimit)

        channel.onMessage = { [weak self] message in
            self?.handle(message)
        }
        channel.onDisconnect = { [weak self] reason in
            self?.handleDisconnect(reason)
        }
        host.attach(link: self)
    }

    func start() {
        channel.start()
    }

    func sendActivate() {
        guard isConnected else { return }
        channel.send(.activate)
    }

    @discardableResult
    func requestProfileSwitch(_ id: UUID) -> Bool {
        guard isConnected else { return false }
        channel.send(.requestProfileSwitch(id))
        return true
    }

    func close() {
        channel.close()
    }

    func shutDown() {
        handledDisconnect = true
        changeCancellable?.cancel()
        changeCancellable = nil
        frameCancellable?.cancel()
        frameCancellable = nil
        hasLease = false
        stoppedForLease = false
        channel.close()
    }

    private func handle(_ message: WindowToEngine) {
        guard handshaken else {
            switch message {
            case .hello(let version):
                guard version == WindowProtocol.version else {
                    channel.close(reason: .protocolMismatch)
                    return
                }
                handshaken = true
                emitSnapshot()
                subscribe()
            default:
                channel.close(reason: .protocolMismatch)
            }
            return
        }

        switch message {
        case .hello:
            channel.close(reason: .protocolMismatch)

        case .setLighting(let profileId, let lighting, let seq):
            noteSeq(seq)
            guard profileId == host.resolvedProfileId else {
                log("вікно: підсвітку профілю \(profileId) проігноровано - діє інший")
                scheduleSnapshot()
                return
            }
            host.setLighting(lighting)

        case .updateProfile(let profile, let seq):
            noteSeq(seq)
            host.updateProfile(profile)

        case .editDraft(let action, let keyName, let profileId, let layer, let seq):
            noteSeq(seq)
            host.editDraft(action, keyName: keyName, profileId: profileId, layer: layer)

        case .applyDraft: host.applyDraft()
        case .discardDraft: host.discardDraft()
        case .discardDraftForProfile(let id): host.discardDraft(forProfile: id)
        case .selectProfile(let id): host.selectProfile(id)
        case .removeProfile(let id): host.removeProfile(id)
        case .setDefaultProfile(let id): host.setDefaultProfile(id)
        case .resetProfileBindings(let id): host.resetProfileBindings(id)
        case .revertProfile(let id): host.revertProfile(id)
        case .revertEditingProfile: host.revertEditingProfile()
        case .reapplyBindings: host.reapplyBindings()
        case .refreshLighting: host.refreshLighting()
        case .updateLightingPolicy(let settings): host.updateLightingPolicy(settings)
        case .setAutoSwitch(let enabled): host.setAutoSwitch(enabled)
        case .addProfile(let profile): host.addProfile(profile)
        case .addImported(let profile, let name): host.addImported(profile, named: name)
        case .overwriteImported(let profile, let name):
            host.overwriteImported(profile, named: name)
        case .setAskingAboutDraft(let asking): host.setAskingAboutDraft(asking)
        case .setWindowState(let visible, let active, let selectedId):
            host.setWindowState(visible: visible, active: active, selectedId: selectedId)

        case .beginRecordingPause: beginRecordingPause()
        case .endRecordingPause: endRecordingPause()

        case .toggleEngine: host.toggleEngine()
        case .startEngine: host.startEngine()
        case .stopEngine: host.stopEngine()
        case .refreshPermissions: host.refreshPermissions()
        case .quit: host.quit()

        case .request(let id, let request):
            answer(request, id: id)
        }
    }

    private func noteSeq(_ seq: UInt64) {
        maxSeq = max(maxSeq, seq)
    }

    private func answer(_ request: WindowRequest, id: UInt64) {
        let reply = perform(request)
        var snapshot = host.makeSnapshot()
        snapshot.protocolVersion = WindowProtocol.version
        snapshot.ackSeq = maxSeq
        revision += 1
        snapshot.revision = revision
        channel.send([.snapshot(snapshot), .reply(id: id, reply)])
    }

    private func perform(_ request: WindowRequest) -> WindowReply {
        switch request {
        case .saveEditingProfile:
            return .saved(host.saveEditingProfile())
        case .duplicateProfile(let profileId):
            return .duplicated(host.duplicateProfile(profileId))
        case .factoryBindings:
            return .factoryBindings(host.factoryBindings())
        case .uniqueName(let base):
            return .uniqueName(host.uniqueName(base: base))

        case .selectProfile(let id):
            host.selectProfile(id)
            return .done
        case .removeProfile(let id):
            host.removeProfile(id)
            return .done
        case .revertProfile(let id):
            host.revertProfile(id)
            return .done
        case .revertEditingProfile:
            host.revertEditingProfile()
            return .done
        case .applyDraft:
            host.applyDraft()
            return .done
        case .discardDraft:
            host.discardDraft()
            return .done
        case .discardDraftForProfile(let id):
            host.discardDraft(forProfile: id)
            return .done
        case .setAskingAboutDraft(let asking):
            host.setAskingAboutDraft(asking)
            return .done
        case .addProfile(let profile):
            host.addProfile(profile)
            return .done
        case .addImported(let profile, let name):
            host.addImported(profile, named: name)
            return .done
        case .overwriteImported(let profile, let name):
            host.overwriteImported(profile, named: name)
            return .done
        case .updateLightingPolicy(let settings):
            host.updateLightingPolicy(settings)
            return .done
        case .saveMacro(let macro):
            return .saved(host.saveMacro(macro))
        case .removeMacro(let id):
            return .saved(host.removeMacro(id))
        case .setMacroInterruption(let value):
            return .saved(host.setMacroInterruption(value))
        case .setSavedColors(let colors):
            host.setSavedColors(colors)
            return .done
        case .setEffectOffMemory(let profileID, let effect):
            host.setEffectOffMemory(effect, profileID: profileID)
            return .done
        case .setKeyPaintMemory(let profileID, let colors):
            host.setKeyPaintMemory(colors, profileID: profileID)
            return .done
        case .setEffectParamsMemory(let profileID, let effect):
            host.setEffectParamsMemory(effect, profileID: profileID)
            return .done
        case .setMacroRecordingSettings(let settings):
            host.setMacroRecordingSettings(settings)
            return .done
        }
    }

    private func beginRecordingPause() {
        guard !hasLease else { return }
        hasLease = true
        guard host.isEngineRunning else {
            return
        }
        stoppedForLease = true
        host.stopEngine()
    }

    private func endRecordingPause() {
        guard hasLease else { return }
        hasLease = false
        guard stoppedForLease else { return }
        stoppedForLease = false
        host.startEngine()
    }

    private func subscribe() {
        changeCancellable = host.changes
            .sink { [weak self] in self?.scheduleSnapshot() }
        frameCancellable = host.frames
            .sink { [weak self] frame in
                guard let self, self.isConnected else { return }
                self.channel.send(.frame(frame), slot: .frame)
            }
    }

    private func scheduleSnapshot() {
        guard isConnected, !snapshotScheduled else { return }
        snapshotScheduled = true
        windowScheduleOnMain(after: 0) { [weak self] in
            guard let self else { return }
            self.snapshotScheduled = false
            guard self.isConnected else { return }
            self.emitSnapshot()
        }
    }

    private func emitSnapshot() {
        var snapshot = host.makeSnapshot()
        snapshot.protocolVersion = WindowProtocol.version
        snapshot.ackSeq = maxSeq
        revision += 1
        snapshot.revision = revision
        channel.send(.snapshot(snapshot), slot: .snapshot)
    }

    private func handleDisconnect(_ reason: WindowDisconnectReason) {
        guard !handledDisconnect else { return }
        handledDisconnect = true

        changeCancellable?.cancel()
        changeCancellable = nil

        endRecordingPause()
        host.setAskingAboutDraft(false)
        host.setWindowState(visible: false, active: false, selectedId: nil)

        frameCancellable?.cancel()
        frameCancellable = nil

        log("вікно: розрив каналу - \(Self.describe(reason))")
        onDisconnect?(reason)
    }

    private static func describe(_ reason: WindowDisconnectReason) -> String {
        switch reason {
        case .eof: return "EOF"
        case .socketError(let code): return "помилка сокета \(code)"
        case .badFrame: return "кадр не декодується"
        case .frameTooLarge: return "кадр понад межу"
        case .outboxOverflow: return "переповнення вихідної черги"
        case .protocolMismatch: return "невідповідна версія протоколу"
        case .requestTimeout: return "таймаут запиту"
        case .closed: return "закрито движком"
        }
    }

    private func log(_ message: String) {
        DiagnosticLog.write(message, to: .engine)
    }
}
