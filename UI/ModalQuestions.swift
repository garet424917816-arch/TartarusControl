import AppKit
import Foundation

@MainActor
protocol ModalQuestionHost: AnyObject {
    var isAskingAboutDraft: Bool { get }
    var draft: BindingDraft? { get }
    var draftIsDirty: Bool { get }
    var deviceMap: DeviceMap? { get }
    var editingProfileId: UUID? { get }
    var hasUnsavedWork: Bool { get }

    var questionProfiles: [Profile] { get }
    var questionStoreIsReadOnly: Bool { get }
    var questionStoreLastError: String? { get }
    func questionHasUnsavedChanges(id: UUID) -> Bool

    func questionChanges(id: UUID) -> [ProfileChange]

    func setAskingAboutDraft(_ asking: Bool)
    func applyDraft()
    func discardDraft()
    func revertEditingProfile()
    func saveEditingProfile() -> Bool
}

enum UnsavedDecision {
    case save
    case discard
    case cancel
}

enum QuitDecision {
    case save
    case quit
    case cancel
}

extension ModalQuestionHost {
    func askAboutPendingDraft() {
        guard !isAskingAboutDraft else { return }
        guard let draft else { return }
        guard draftIsDirty else {
            discardDraft()
            return
        }

        let keyName = deviceMap?.key(named: draft.keyName)?.label ?? draft.keyName
        let profileName = questionProfiles.first { $0.id == draft.profileId }?.name
            ?? String(localized: "(no longer exists)")

        let alert = NSAlert()
        alert.messageText = String(localized: "Changes not applied")
        alert.informativeText = String(localized: "Key \(keyName) in profile “\(profileName)” has an unapplied binding. Apply it or discard it?")
        alert.addButton(withTitle: String(localized: "Apply"))
        alert.addButton(withTitle: String(localized: "Discard"))

        setAskingAboutDraft(true)
        defer { setAskingAboutDraft(false) }

        if alert.runModal() == .alertFirstButtonReturn {
            applyDraft()
        } else {
            discardDraft()
        }
    }

    func confirmProfileChange() -> Bool {
        guard hasUnsavedWork else { return true }
        switch askAboutUnsavedChanges() {
        case .save:
            guard saveEditingProfile() else {
                reportSaveFailure()
                return false
            }
            return true
        case .discard:
            revertEditingProfile()
            return true
        case .cancel:
            return false
        }
    }

    func reportSaveFailure() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Could not save the profile")
        alert.informativeText = questionStoreLastError
            ?? String(localized: "The write did not complete, so the changes remain unsaved.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }

    private func askAboutUnsavedChanges() -> UnsavedDecision {
        guard !isAskingAboutDraft else { return .cancel }
        let name = editingProfileId
            .flatMap { id in questionProfiles.first { $0.id == id }?.name } ?? ""

        let alert = NSAlert()
        alert.messageText = String(localized: "Profile “\(name)” has unsaved changes")
        var lines = editingProfileId.map { questionChanges(id: $0).map(changeLine) } ?? []
        if let draft, draft.profileId == editingProfileId, draftIsDirty {
            let keyName = deviceMap?.key(named: draft.keyName)?.label ?? draft.keyName
            lines.append(String(localized: "Unapplied edit to key \(keyName)"))
        }
        let question = String(localized: "Save them before switching?")
        alert.informativeText = lines.isEmpty
            ? question
            : lines.map { "- \($0)" }.joined(separator: "\n") + "\n\n" + question
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Don’t Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.buttons.last?.keyEquivalent = "\u{1b}"

        if questionStoreIsReadOnly {
            alert.buttons.first?.isEnabled = false
            if let error = questionStoreLastError {
                alert.informativeText += "\n\n" + error
            }
        }

        setAskingAboutDraft(true)
        defer { setAskingAboutDraft(false) }

        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .discard
        default: return .cancel
        }
    }

    func askAboutUnsavedOnQuit() -> QuitDecision {
        guard !isAskingAboutDraft else { return .cancel }

        let dirtyDraft = draftIsDirty ? draft : nil
        var parts: [String] = []
        for profile in questionProfiles {
            let hasDraft = dirtyDraft?.profileId == profile.id
            guard hasDraft || questionHasUnsavedChanges(id: profile.id) else { continue }
            var lines = questionChanges(id: profile.id).map(changeLine)
            if hasDraft, let dirtyDraft {
                let keyName = deviceMap?.key(named: dirtyDraft.keyName)?.label ?? dirtyDraft.keyName
                lines.append(String(localized: "Unapplied edit to key \(keyName)"))
            }
            guard !lines.isEmpty else { continue }
            parts.append(String(localized: "Profile “\(profile.name)”:")
                + "\n" + lines.map { "- \($0)" }.joined(separator: "\n"))
        }
        parts.append(String(localized: "Save them before quitting? Unsaved changes will be lost."))

        let alert = NSAlert()
        alert.messageText = String(localized: "You have unsaved changes")
        alert.informativeText = parts.joined(separator: "\n\n")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Quit"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.buttons.last?.keyEquivalent = "\u{1b}"

        if questionStoreIsReadOnly {
            alert.buttons.first?.isEnabled = false
            if let error = questionStoreLastError {
                alert.informativeText += "\n\n" + error
            }
        }

        NSApp.activate(ignoringOtherApps: true)

        setAskingAboutDraft(true)
        defer { setAskingAboutDraft(false) }

        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .quit
        default: return .cancel
        }
    }

    private func changeLine(_ change: ProfileChange) -> String {
        switch change {
        case .newProfile:
            return String(localized: "New profile, not saved yet")
        case .name:
            return String(localized: "Name")
        case .appBinding:
            return String(localized: "Application binding")
        case .isDefault:
            return String(localized: "Default profile")
        case .keyBindings(let keys):
            return String(localized: "Key bindings: \(keys.joined(separator: ", "))")
        case .hypershift(let keys):
            return String(localized: "Hypershift: \(keys.joined(separator: ", "))")
        case .effect(let from, let to):
            return String(localized: "Lighting: effect “\(from.localizedTitle)” -> “\(to.localizedTitle)”")
        case .effectSettings(let effect):
            return String(localized: "Effect settings “\(effect.localizedTitle)”")
        case .customPaint(let keys):
            return String(localized: "Paint of effect “\(customEffectTitle)”: \(keys.joined(separator: ", "))")
        case .keyReaction:
            return String(localized: "Key ripples")
        case .brightness:
            return String(localized: "Brightness")
        case .paintMemory(let keys):
            guard !keys.isEmpty else {
                return String(localized: "Paint memory of effect “\(customEffectTitle)”: all keys off")
            }
            return String(localized: "Paint memory of effect “\(customEffectTitle)”: \(keys.joined(separator: ", "))")
        case .offMemory:
            return String(localized: "Off memory")
        case .paramsMemory(let effects):
            let titles = effects.map { String(localized: "effect “\($0.localizedTitle)”") }
                .joined(separator: ", ")
            return String(localized: "Parameters memory: \(titles)")
        case .other:
            return String(localized: "Other changes")
        }
    }
}

private let customEffectTitle = Profile.Lighting.Effect.customFrame(KeyColors()).localizedTitle

extension WindowModel {
    func confirmMacroChange() -> Bool {
        macroRecorderCancel?()
        guard let draft = macroDraft, draft.isDirty else { return true }

        let alert = NSAlert()
        alert.messageText = String(localized: "Macro “\(draft.name)” has unsaved changes")
        alert.informativeText = String(localized: "Save them before closing the editor?")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Don’t Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.buttons.last?.keyEquivalent = "\u{1b}"
        if store.isReadOnly {
            alert.buttons.first?.isEnabled = false
            if let error = store.lastError {
                alert.informativeText += "\n\n" + error
            }
        } else if let nameError = macroDraftNameError {
            alert.buttons.first?.isEnabled = false
            alert.informativeText += "\n\n" + nameError
        }

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            guard saveMacroDraft() else {
                let failure = NSAlert()
                failure.messageText = String(localized: "Could not save the macro")
                failure.informativeText = store.lastError
                    ?? String(localized: "The write did not complete, so the changes remain unsaved.")
                failure.alertStyle = .warning
                failure.addButton(withTitle: String(localized: "OK"))
                failure.runModal()
                return false
            }
            return true
        case .alertSecondButtonReturn:
            discardMacroDraft()
            return true
        default:
            return false
        }
    }
}
