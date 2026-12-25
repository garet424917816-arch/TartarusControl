import Foundation

enum WindowProtocol {
    static let version = 10
}

enum WindowToEngine: Codable, Equatable, Sendable {
    case hello(protocolVersion: Int)

    case setLighting(profileId: UUID, lighting: Profile.Lighting, seq: UInt64)

    case updateProfile(_ profile: Profile, seq: UInt64)

    case editDraft(_ action: Action?, keyName: String, profileId: UUID,
                   layer: BindingLayer, seq: UInt64)

    case applyDraft
    case discardDraft
    case discardDraftForProfile(_ id: UUID)
    case selectProfile(_ id: UUID)
    case removeProfile(_ id: UUID)
    case setDefaultProfile(_ id: UUID)
    case resetProfileBindings(_ id: UUID)
    case revertProfile(_ id: UUID)
    case revertEditingProfile
    case reapplyBindings
    case refreshLighting
    case updateLightingPolicy(_ settings: LightingPolicySettings)
    case setAutoSwitch(_ enabled: Bool)
    case addProfile(_ profile: Profile)
    case addImported(_ profile: Profile, named: String)
    case overwriteImported(_ profile: Profile, named: String)
    case setAskingAboutDraft(_ asking: Bool)

    case setWindowState(visible: Bool, active: Bool, selectedId: UUID?)

    case beginRecordingPause
    case endRecordingPause

    case toggleEngine
    case startEngine
    case stopEngine
    case refreshPermissions

    case quit

    case request(id: UInt64, _ request: WindowRequest)
}

enum WindowRequest: Codable, Equatable, Sendable {
    case saveEditingProfile
    case duplicateProfile(_ id: UUID)
    case factoryBindings
    case uniqueName(base: String)

    case selectProfile(_ id: UUID)
    case removeProfile(_ id: UUID)
    case revertProfile(_ id: UUID)
    case revertEditingProfile
    case applyDraft
    case discardDraft
    case discardDraftForProfile(_ id: UUID)
    case setAskingAboutDraft(_ asking: Bool)
    case addProfile(_ profile: Profile)
    case addImported(_ profile: Profile, named: String)
    case overwriteImported(_ profile: Profile, named: String)
    case updateLightingPolicy(_ settings: LightingPolicySettings)

    case saveMacro(Macro)
    case removeMacro(UUID)

    case setMacroInterruption(MacroInterruption)

    case setSavedColors(SavedColors)

    case setEffectOffMemory(profileID: UUID, effect: Profile.Lighting.Effect)
    case setKeyPaintMemory(profileID: UUID, colors: KeyColors)
    case setEffectParamsMemory(profileID: UUID, effect: Profile.Lighting.Effect)

    case setMacroRecordingSettings(MacroRecordingSettings)
}

enum EngineToWindow: Codable, Equatable, Sendable {
    case snapshot(EngineSnapshot)

    case frame(Frame?)

    case reply(id: UInt64, _ reply: WindowReply)

    case activate

    case requestProfileSwitch(UUID)
}

enum ProfileSwitchRoute: Equatable, Sendable {
    case applyDirectly
    case askWindow

    static func route(editingProfileId: UUID?) -> ProfileSwitchRoute {
        editingProfileId == nil ? .applyDirectly : .askWindow
    }
}

enum WindowReply: Codable, Equatable, Sendable {
    case saved(Bool)
    case duplicated(Profile?)
    case factoryBindings([String: Action])
    case uniqueName(String)

    case done

    var savedValue: Bool? {
        if case .saved(let value) = self { return value }
        return nil
    }

    var duplicatedValue: Profile? {
        if case .duplicated(let profile) = self { return profile }
        return nil
    }

    var factoryBindingsValue: [String: Action]? {
        if case .factoryBindings(let bindings) = self { return bindings }
        return nil
    }

    var uniqueNameValue: String? {
        if case .uniqueName(let name) = self { return name }
        return nil
    }
}

enum EngineRunState: Codable, Equatable, Sendable {
    case idle
    case running
    case failed(String)

    var isRunning: Bool { self == .running }

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }
}

enum WindowDeviceState: Codable, Equatable, Sendable {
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

struct EngineSnapshot: Codable, Equatable, Sendable {
    var protocolVersion: Int
    var ackSeq: UInt64

    var state: EngineRunState

    var profiles: [Profile]
    var savedProfiles: [Profile]
    var activeProfileId: UUID?
    var storeLastError: String?
    var isReadOnly: Bool

    var resolvedProfile: Profile?
    var editingProfileId: UUID?
    var appliedProfileId: UUID?
    var isAutoSwitched: Bool
    var activeProfileName: String?
    var autoSwitchEnabled: Bool

    var draft: BindingDraft?
    var draftIsDirty: Bool
    var hasUnsavedWork: Bool
    var isAskingAboutDraft: Bool

    var deviceState: WindowDeviceState
    var deviceName: String?
    var mapError: String?
    var frontmostAppName: String?

    var permissionsAllGranted: Bool

    var lightingLastError: String?

    var lightingPolicy: LightingPolicySettings = .default

    var revision: UInt64 = 0

    var macros: [Macro] = []

    var macroInterruption: MacroInterruption = .default

    var savedColors: SavedColors = SavedColors()

    var macroRecording: MacroRecordingSettings = MacroRecordingSettings()

    var lightingMemory: LightingMemoryLayers = LightingMemoryLayers()
}
