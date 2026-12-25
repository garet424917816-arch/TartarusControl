import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct BindingEditorView: View {
    let map: DeviceMap
    let bindings: [String: Action]
    let accent: Color
    let ink: Color
    @ObservedObject var selection: KeySelection
    @ObservedObject var coordinator: WindowModel
    let profileNames: [UUID: String]
    let macroNames: [UUID: String]
    let openMacros: (UUID?) -> Void

    @StateObject private var recorder = KeystrokeRecorder()

    @State private var pickedKind: Kind?

    @State private var noKeyPending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let key = selectedKey {
                header(key)
                if coordinator.store.isReadOnly {
                    readOnlyNotice
                } else if coordinator.isAskingAboutDraft {
                    EmptyView()
                } else if let pending = foreignDraft {
                    foreignDraftPanel(pending)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Metrics.editorSpacing) {
                            actionKeys(key)
                            if turnsLayerOn(key) {
                                note(String(localized: "This key turns the Hypershift layer on. It has no binding inside the layer."))
                            } else {
                                kindPicker(key)
                                details(key)
                            }
                            draftPanel
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Metrics.editorPadding)
                    }
                }
            } else {
                empty
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: selection.selected) { _, _ in
            recorder.cancel()
            pickedKind = nil
            noKeyPending = false
        }
        .onChange(of: coordinator.editingLayer) { _, _ in
            recorder.cancel()
            pickedKind = nil
            noKeyPending = false
        }
        .onChange(of: coordinator.resolvedProfile?.id) { _, _ in noKeyPending = false }
        .onChange(of: coordinator.hasPendingDraft) { _, _ in noKeyPending = false }
        .onChange(of: selectedKey.flatMap { action(for: $0) }) { _, _ in noKeyPending = false }
        .onDisappear { recorder.cancel() }
    }

    private var selectedKey: DeviceMap.Key? {
        selection.selected.flatMap { map.key(named: $0) }
    }

    private var layer: BindingLayer { coordinator.editingLayer }

    private func draft(for key: DeviceMap.Key) -> BindingDraft? {
        guard let draft = coordinator.draft,
              draft.profileId == coordinator.resolvedProfile?.id,
              draft.keyName == key.name,
              draft.layer == layer else { return nil }
        return draft
    }

    private var foreignDraft: BindingDraft? {
        guard let draft = coordinator.draft else { return nil }
        guard draft.profileId == coordinator.resolvedProfile?.id,
              draft.keyName == selection.selected,
              draft.layer == layer else { return draft }
        return nil
    }

    private func action(for key: DeviceMap.Key) -> Action? {
        if let pending = draft(for: key) { return pending.action }
        if layer == .hypershift {
            return coordinator.resolvedProfile?.hypershiftLayer[key.name]
        }
        return bindings[key.name]
    }

    private func turnsLayerOn(_ key: DeviceMap.Key) -> Bool {
        layer == .hypershift
            && coordinator.resolvedProfile?.hypershiftHoldKeys.contains(key.name) == true
    }

    private var draftPanel: some View {
        VStack(alignment: .leading, spacing: Metrics.editorControlSpacing) {
            draftButtons
            Text(coordinator.draftIsDirty ? String(localized: "has unapplied changes") : "")
                .font(.system(size: Metrics.draftStatusFontSize))
                .foregroundStyle(Theme.warning)
                .frame(minHeight: Metrics.draftStatusMinHeight, alignment: .leading)
        }
    }

    private var draftButtons: some View {
        HStack(spacing: Metrics.editorActionGap) {
            Button { coordinator.applyDraft() } label: {
                Text(String(localized: "Apply"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PanelButtonStyle(height: Metrics.editorActionHeight,
                                          radius: Theme.rowRadius,
                                          weight: .medium,
                                          tone: .accent(ink)))
            .disabled(!coordinator.draftIsDirty)
            Button { coordinator.discardDraft() } label: {
                Text(String(localized: "Discard"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PanelButtonStyle(height: Metrics.editorActionHeight,
                                          radius: Theme.rowRadius,
                                          weight: .medium))
            .disabled(!coordinator.hasPendingDraft)
        }
    }

    private func foreignDraftPanel(_ pending: BindingDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Unapplied changes"))
                .font(.callout.weight(.medium))
            Text(String(localized: "They apply to profile “\(profileName(pending.profileId))”, key \(keyLabel(pending.keyName)). Apply them or discard them. Otherwise, you cannot edit anything else."))
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            draftButtons
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Metrics.editorPadding)
    }

    private func profileName(_ id: UUID) -> String {
        coordinator.store.profiles.first { $0.id == id }?.name ?? String(localized: "(no longer exists)")
    }

    private func keyLabel(_ name: String) -> String {
        map.key(named: name)?.label ?? name
    }

    private func header(_ key: DeviceMap.Key) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: Metrics.effectButtonSpacing) {
                Text(key.label)
                    .font(.system(size: Metrics.editorTitleFontSize, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                if layer == .hypershift {
                    Text("· \(String(localized: "Hypershift"))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            Text(key.hint)
                .font(.system(size: Metrics.editorDescriptionFontSize))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Metrics.editorPadding)
        .padding(.top, Metrics.editorPadding)
    }

    private var readOnlyNotice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Editing is disabled"))
                .font(.callout.weight(.medium))
                .foregroundStyle(Theme.primaryText)
            Text(String(localized: "The profiles file could not be read at launch, so writing is blocked to avoid losing the existing file. The editor and profile actions are unavailable in this session."))
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(Metrics.editorPadding)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "No key selected"))
                .font(.callout.weight(.medium))
            Text(String(localized: "Click a key in the list on the left or on the layout. Its binding will appear here."))
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(Metrics.editorPadding)
    }

    private func actionKeys(_ key: DeviceMap.Key) -> some View {
        let own = action(for: key)
        let shown: Action?
        if layer == .hypershift, own == nil {
            shown = coordinator.resolvedProfile?.keyBindings[key.name]
        } else {
            shown = own
        }
        let caps = keycaps(for: shown, for: key)
        return Group {
            if caps.isEmpty {
                Text(KeyAssignment.displayName(shown, for: key,
                                               profileNames: profileNames,
                                               macroNames: macroNames))
                    .font(.system(size: Metrics.editorActionTextSize, weight: .medium))
                    .foregroundStyle(KeyAssignment.state(shown, for: key) == .disabled
                                     ? Theme.disabledText : Theme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                FlowLayout(spacing: Metrics.keycapSpacing) {
                    ForEach(Array(caps.enumerated()), id: \.offset) { _, cap in
                        KeycapView(text: cap)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: Metrics.keycapMinSize, alignment: .leading)
    }

    private func keycaps(for action: Action?, for key: DeviceMap.Key) -> [String] {
        guard let action else { return [] }
        switch action {
        case .keystroke(let code, let modifiers):
            if action == KeyAssignment.factoryAction(for: key) {
                return [KeyNames.symbol(for: code)]
            }
            if let full = Action.Modifiers.standalone(keyCode: code, extra: modifiers) {
                return modifierKeycaps(full)
            }
            return modifierKeycaps(modifiers) + [KeyNames.symbol(for: code)]
        case .sequence(let steps):
            return steps.map {
                Action.combinationLabel(keyCode: $0.keyCode, modifiers: $0.modifiers)
            }
        default:
            return []
        }
    }

    private func modifierKeycaps(_ modifiers: Action.Modifiers) -> [String] {
        var result: [String] = []
        if modifiers.contains(.control) { result.append("⌃") }
        if modifiers.contains(.option) { result.append("⌥") }
        if modifiers.contains(.shift) { result.append("⇧") }
        if modifiers.contains(.command) { result.append("⌘") }
        return result
    }

    private func kindPicker(_ key: DeviceMap.Key) -> some View {
        field(String(localized: "Binding Type")) {
            DropdownField(height: Metrics.editorFieldHeight) {
                Text(kind(of: key).title)
            } content: {
                ForEach(kinds(for: key, including: kind(of: key))) { option in
                    MenuChoice(option.title, isSelected: option == kind(of: key)) {
                        pick(option, for: key)
                    }
                }
            }
        }
    }

    private func pick(_ kind: Kind, for key: DeviceMap.Key) {
        guard selection.selected == key.name else { return }
        pickedKind = kind
        noKeyPending = false
        apply(kind, to: key)
    }

    private func kinds(for key: DeviceMap.Key, including current: Kind) -> [Kind] {
        var result = Kind.allCases.filter { kind in
            switch kind {
            case .sameAsNormal: return layer == .hypershift
            case .hypershift: return layer == .normal
            case .factory:
                return layer == .normal || KeyAssignment.factoryAction(for: key) != nil
            case .disabled:
                return KeyAssignment.factoryAction(for: key) != nil || key.trigger.needsMouseInterface
            case .mouseButton: return key.trigger.needsMouseInterface
            case .profileSwitch: return coordinator.store.profiles.count > 1
            case .unsupported: return false
            default: return true
            }
        }
        if !result.contains(current) { result.append(current) }
        return result
    }

    enum Kind: Hashable, CaseIterable, Identifiable {
        case sameAsNormal
        case factory
        case keystroke
        case sequence
        case macro
        case mouseButton
        case launchApp
        case disabled
        case hypershift
        case profileSwitch
        case unsupported

        var id: Self { self }

        var title: String {
            switch self {
            case .sameAsNormal: return String(localized: "Same as Normal")
            case .factory: return String(localized: "Factory")
            case .keystroke: return String(localized: "Keystroke")
            case .sequence: return String(localized: "Sequence")
            case .macro: return String(localized: "Macro")
            case .mouseButton: return String(localized: "Mouse Button")
            case .launchApp: return String(localized: "Launch App")
            case .disabled: return String(localized: "Disabled")
            case .hypershift: return String(localized: "Hypershift")
            case .profileSwitch: return String(localized: "Profile")
            case .unsupported: return String(localized: "No editor for this action")
            }
        }

        init(of action: Action?, for key: DeviceMap.Key, in layer: BindingLayer = .normal) {
            if layer == .hypershift, action == nil { self = .sameAsNormal; return }
            if KeyAssignment.isFactory(action, for: key) { self = .factory; return }
            guard let action else { self = .disabled; return }
            switch action {
            case Action.none: self = .disabled
            case .keystroke: self = .keystroke
            case .sequence: self = .sequence
            case .macro: self = .macro
            case .mouseButton: self = .mouseButton
            case .launchApp: self = .launchApp
            case .hypershiftHold: self = .hypershift
            case .profileSwitch: self = .profileSwitch
            default: self = .unsupported
            }
        }
    }

    private func apply(_ kind: Kind, to key: DeviceMap.Key) {
        switch kind {
        case .sameAsNormal:
            write(nil, key)
        case .factory:
            write(KeyAssignment.factoryAction(for: key), key)
        case .keystroke:
            let carried = carriedKeystroke(key)
            write(.keystroke(keyCode: carried.code, modifiers: carried.modifiers), key)
        case .sequence:
            let carried = carriedKeystroke(key)
            write(.sequence(steps: [Action.Step(keyCode: carried.code,
                                                modifiers: carried.modifiers)]), key)
        case .macro:
            guard let first = sortedMacros.first else { return }
            write(.macro(macroId: first.id, playback: .once), key)
        case .mouseButton:
            write(.mouseButton(button: mouseButton(key), modifiers: modifiers(of: key)), key)
        case .launchApp:
            guard let bundleId = chooseApplication() else { return }
            write(.launchApp(bundleId: bundleId), key)
        case .disabled:
            write(Action.none, key)
        case .hypershift:
            write(.hypershiftHold, key)
        case .profileSwitch:
            guard let target = defaultSwitchTarget else { return }
            write(.profileSwitch(profileId: target), key)
        case .unsupported:
            break
        }
    }

    private func carriedKeystroke(_ key: DeviceMap.Key) -> Keystroke {
        let code = keystroke(key).code
        let own = Action.Modifiers.standalone(keyCode: code, extra: []) ?? []
        return Keystroke(code: code, modifiers: modifiers(of: key).subtracting(own))
    }

    private func isNoKey(_ key: DeviceMap.Key) -> Bool {
        let step: (CGKeyCode, Action.Modifiers)
        switch action(for: key) {
        case .keystroke(let code, let modifiers)?: step = (code, modifiers)
        case .sequence(let steps)?:
            guard let first = steps.first else { return false }
            step = (first.keyCode, first.modifiers)
        default: return false
        }
        return Action.Modifiers.standalone(keyCode: step.0, extra: step.1) != nil
    }

    private func showsNoKey(_ key: DeviceMap.Key) -> Bool {
        noKeyPending || (kind(of: key) == .keystroke && isNoKey(key))
    }

    private var defaultSwitchTarget: UUID? {
        let current = coordinator.resolvedProfile?.id
        return coordinator.store.profiles.first { $0.id != current }?.id
            ?? coordinator.store.profiles.first?.id
    }

    private func kind(of key: DeviceMap.Key) -> Kind {
        let actual = Kind(of: action(for: key), for: key, in: layer)
        guard let pickedKind else { return actual }
        if pickedKind == .macro, coordinator.store.macros.isEmpty { return .macro }
        guard pickedKind == .keystroke, actual == .factory else { return actual }
        return pickedKind
    }

    @ViewBuilder
    private func details(_ key: DeviceMap.Key) -> some View {
        switch kind(of: key) {
        case .sameAsNormal:
            note(String(localized: "Inherited from the Normal layer."))
        case .keystroke:
            keystrokeEditor(key)
        case .sequence:
            sequenceEditor(key)
        case .macro:
            macroEditor(key)
        case .mouseButton:
            mouseButtonEditor(key)
        case .profileSwitch:
            profilePicker(key)
        case .launchApp:
            launchAppEditor(key)
        case .factory:
            note(factoryNote(key))
        case .disabled:
            note(String(localized: "The key does nothing, and it does not send its factory symbol either. The engine suppresses all Tartarus events."))
        case .hypershift:
            note(String(localized: "While the key is held, the profile’s Hypershift layer applies. Edit the layer with the Hypershift switch above the layout."))
        case .unsupported:
            note(String(localized: "This binding is already in the profile, but there is no editor for it. Choosing another type will overwrite it."))
        }
    }

    private func factoryNote(_ key: DeviceMap.Key) -> String {
        switch key.trigger {
        case .key(let code), .modifier(let code):
            return String(localized: "The key sends its factory symbol: \(KeyNames.symbol(for: code)).")
        case .wheel:
            return String(localized: "Without a binding, the wheel scrolls as it does from the factory. Scrolling cannot be expressed in the model.")
        case .mouseButton:
            return String(localized: "Without a binding, clicking the wheel presses the middle mouse button and holds it while the wheel is held down.")
        }
    }

    private func keystrokeEditor(_ key: DeviceMap.Key) -> some View {
        let current = keystroke(key)
        return VStack(alignment: .leading, spacing: Metrics.editorSpacing) {
            field(String(localized: "Key")) {
                DropdownField(height: Metrics.editorFieldHeight) {
                    Text(showsNoKey(key)
                         ? String(localized: "No key")
                         : KeyNames.symbol(for: current.code))
                } content: {
                    MenuChoice(String(localized: "No key"),
                               isSelected: showsNoKey(key)) {
                        chooseKey(nil, for: key)
                    }
                    if !KeyNames.contains(current.code) {
                        MenuChoice(KeyNames.symbol(for: current.code),
                                   isSelected: !showsNoKey(key)
                                       && keystroke(key).code == current.code) {
                            chooseKey(current.code, for: key)
                        }
                    }
                    ForEach(KeyNames.editorSections) { section in
                        Section(section.title) {
                            ForEach(section.entries) { entry in
                                MenuChoice(entry.symbol,
                                           isSelected: !showsNoKey(key)
                                               && keystroke(key).code == entry.code) {
                                    chooseKey(entry.code, for: key)
                                }
                            }
                        }
                    }
                }

                if noKeyPending {
                    note(String(localized: "Turn on at least one modifier below."))
                }
            }

            modifierRow(key)

            recordControl(title: String(localized: "Record Keystroke"),
                          systemImage: "record.circle") {
                let coordinator = self.coordinator
                noKeyPending = false
                record(key) { code, modifiers, profileId, layer in
                    coordinator.editDraft(.keystroke(keyCode: code, modifiers: modifiers),
                                          for: key.name, in: profileId, layer: layer)
                }
            }
        }
    }

    private func chooseKey(_ code: CGKeyCode?, for key: DeviceMap.Key) {
        guard let code else {
            if isNoKey(key) { return }
            if let noKey = Action.modifiersOnly(modifiers(of: key)) {
                write(noKey, key)
            } else {
                noKeyPending = true
            }
            return
        }
        noKeyPending = false
        write(.keystroke(keyCode: code, modifiers: modifiers(of: key)), key)
    }

    private func sequenceEditor(_ key: DeviceMap.Key) -> some View {
        let steps = sequence(key)
        return VStack(alignment: .leading, spacing: Metrics.editorSpacing) {
            field(String(localized: "Combinations")) {
                if steps.isEmpty {
                    note(String(localized: "The list is empty. Add a combination."))
                } else {
                    VStack(alignment: .leading, spacing: Metrics.effectButtonSpacing) {
                        ForEach(Array(steps.indices), id: \.self) { index in
                            stepRow(index: index, step: steps[index],
                                    count: steps.count, key: key)
                        }
                    }
                }
            }

            recordControl(title: String(localized: "Add Combination"),
                          systemImage: "plus.circle") { recordStep(key) }
        }
    }

    private func stepRow(index: Int, step: Action.Step,
                         count: Int, key: DeviceMap.Key) -> some View {
        HStack(spacing: Metrics.effectButtonSpacing) {
            Text("\(index + 1).")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.mutedText)
            Text(Action.combinationLabel(keyCode: step.keyCode, modifiers: step.modifiers))
                .font(.callout)
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            stepButton("chevron.up", disabled: index == 0) {
                write(.sequence(steps: SequenceEditing.moving(at: index, by: -1,
                                                              in: sequence(key))), key)
            }
            stepButton("chevron.down", disabled: index == count - 1) {
                write(.sequence(steps: SequenceEditing.moving(at: index, by: 1,
                                                              in: sequence(key))), key)
            }
            stepButton("trash", disabled: count == 1) {
                write(.sequence(steps: SequenceEditing.removing(at: index,
                                                                from: sequence(key))), key)
            }
        }
    }

    private func stepButton(_ systemName: String, disabled: Bool,
                            _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .foregroundStyle(disabled ? Theme.mutedText : Theme.primaryText)
        .disabled(disabled)
    }

    private func sequence(_ key: DeviceMap.Key) -> [Action.Step] {
        if case .sequence(let steps)? = action(for: key) { return steps }
        return []
    }

    private func recordStep(_ key: DeviceMap.Key) {
        let coordinator = self.coordinator
        record(key) { code, modifiers, profileId, layer in
            let steps = BindingEditorView.currentSteps(for: key.name,
                                                       in: profileId,
                                                       layer: layer,
                                                       coordinator: coordinator)
            coordinator.editDraft(
                .sequence(steps: SequenceEditing.appending(
                    Action.Step(keyCode: code, modifiers: modifiers), to: steps)),
                for: key.name, in: profileId, layer: layer)
        }
    }

    private static func currentSteps(for keyName: String, in profileId: UUID,
                                     layer: BindingLayer,
                                     coordinator: WindowModel) -> [Action.Step] {
        if let draft = coordinator.draft, draft.profileId == profileId,
           draft.keyName == keyName, draft.layer == layer,
           case .sequence(let steps)? = draft.action {
            return steps
        }
        if let profile = coordinator.store.profiles.first(where: { $0.id == profileId }),
           case .sequence(let steps)? = profile.bindings(in: layer)[keyName] {
            return steps
        }
        return []
    }

    private enum PlaybackKind: Hashable { case once, times, whileHeld, toggle }

    private var sortedMacros: [Macro] {
        coordinator.store.macros.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func macroId(_ key: DeviceMap.Key) -> UUID? {
        if case .macro(let id, _)? = action(for: key) { return id }
        return nil
    }

    private func playback(_ key: DeviceMap.Key) -> Action.Playback {
        if case .macro(_, let playback)? = action(for: key) { return playback }
        return .once
    }

    private func playbackKind(_ key: DeviceMap.Key) -> PlaybackKind {
        switch playback(key) {
        case .once: return .once
        case .times: return .times
        case .whileHeld: return .whileHeld
        case .toggle: return .toggle
        }
    }

    private func repeatCount(_ key: DeviceMap.Key) -> Int {
        if case .times(let count) = playback(key) { return count }
        return 2
    }

    private func selectPlayback(_ kind: PlaybackKind, for key: DeviceMap.Key) {
        guard let id = macroId(key) else { return }
        switch kind {
        case .once:
            write(.macro(macroId: id, playback: .once), key)
        case .times:
            write(.macro(macroId: id, playback: .times(count: repeatCount(key))), key)
        case .whileHeld:
            write(.macro(macroId: id, playback: .whileHeld), key)
        case .toggle:
            write(.macro(macroId: id, playback: .toggle), key)
        }
    }

    private func macroEditor(_ key: DeviceMap.Key) -> some View {
        let macros = sortedMacros
        return VStack(alignment: .leading, spacing: Metrics.editorSpacing) {
            if macros.isEmpty {
                note(String(localized: "No macros yet"))
                Button(String(localized: "Create Macro")) { openMacros(nil) }
                    .buttonStyle(PanelButtonStyle())
            } else {
                field(String(localized: "Macro")) {
                    DropdownField(height: Metrics.editorFieldHeight) {
                        Text(macroTitle(key, macros: macros))
                    } content: {
                        if let current = macroId(key),
                           !macros.contains(where: { $0.id == current }) {
                            MenuChoice(String(localized: "(no longer exists)"),
                                       isSelected: true) {
                                write(.macro(macroId: current, playback: playback(key)), key)
                            }
                        }
                        ForEach(macros) { macro in
                            MenuChoice(macro.name,
                                       isSelected: (macroId(key) ?? macros.first?.id) == macro.id) {
                                write(.macro(macroId: macro.id, playback: playback(key)), key)
                            }
                        }
                    }
                }

                field(String(localized: "Playback")) {
                    VStack(alignment: .leading, spacing: Metrics.editorControlSpacing) {
                        DropdownField(height: Metrics.editorFieldHeight) {
                            Text(playbackTitle(playbackKind(key)))
                        } content: {
                            MenuChoice(playbackTitle(.once),
                                       isSelected: playbackKind(key) == .once) {
                                selectPlayback(.once, for: key)
                            }
                            MenuChoice(playbackTitle(.times),
                                       isSelected: playbackKind(key) == .times) {
                                selectPlayback(.times, for: key)
                            }
                            MenuChoice(playbackTitle(.whileHeld),
                                       isSelected: playbackKind(key) == .whileHeld) {
                                selectPlayback(.whileHeld, for: key)
                            }
                            MenuChoice(playbackTitle(.toggle),
                                       isSelected: playbackKind(key) == .toggle) {
                                selectPlayback(.toggle, for: key)
                            }
                        }

                        if playbackKind(key) == .times {
                            Stepper(value: Binding(
                                get: { repeatCount(key) },
                                set: { count in
                                    guard let id = macroId(key) else { return }
                                    write(.macro(macroId: id,
                                                 playback: .times(count: count)), key)
                                }
                            ), in: 1...Timings.macroMaxRepeatCount) {
                                Text("\(String(localized: "Times")): \(repeatCount(key))")
                                    .font(.caption.monospacedDigit())
                            }
                            .controlSize(.small)
                        }
                    }
                }

                Button(String(localized: "Open in MACROS")) {
                    guard let id = macroId(key) else { return }
                    openMacros(id)
                }
                .buttonStyle(PanelButtonStyle())
            }
        }
    }

    private func macroTitle(_ key: DeviceMap.Key, macros: [Macro]) -> String {
        guard let id = macroId(key) else { return macros.first?.name ?? "" }
        return macros.first { $0.id == id }?.name
            ?? String(localized: "(no longer exists)")
    }

    private func playbackTitle(_ kind: PlaybackKind) -> String {
        switch kind {
        case .once: return String(localized: "Once")
        case .times: return String(localized: "Repeat N Times")
        case .whileHeld: return String(localized: "While Held")
        case .toggle: return String(localized: "Toggle")
        }
    }

    private func mouseButtonEditor(_ key: DeviceMap.Key) -> some View {
        VStack(alignment: .leading, spacing: Metrics.editorSpacing) {
            field(String(localized: "Button")) {
                DropdownField(height: Metrics.editorFieldHeight) {
                    Text(mouseButton(key).label)
                } content: {
                    ForEach(Action.MouseButton.allCases, id: \.self) { button in
                        MenuChoice(button.label,
                                   isSelected: mouseButton(key) == button) {
                            write(.mouseButton(button: button,
                                               modifiers: modifiers(of: key)), key)
                        }
                    }
                }
            }

            modifierRow(key)

            note(String(localized: "The button is held while the key is held: pressing sends mouseDown, releasing sends mouseUp. A click happens at the current cursor position. Two quick presses give a double-click."))
        }
    }

    private func mouseButton(_ key: DeviceMap.Key) -> Action.MouseButton {
        if case .mouseButton(let button, _)? = action(for: key) { return button }
        return .left
    }

    private func modifiers(of key: DeviceMap.Key) -> Action.Modifiers {
        switch action(for: key) {
        case .keystroke(let code, let modifiers)?:
            return Action.Modifiers.standalone(keyCode: code, extra: modifiers) ?? modifiers
        case .sequence(let steps)?:
            guard let first = steps.first else { return [] }
            return Action.Modifiers.standalone(keyCode: first.keyCode, extra: first.modifiers)
                ?? first.modifiers
        case .mouseButton(_, let modifiers)?: return modifiers
        default: return []
        }
    }

    private func modifierRow(_ key: DeviceMap.Key) -> some View {
        field(String(localized: "Modifiers")) {
            HStack(spacing: Metrics.modifierRowSpacing) {
                modifierButton(.control, "⌃", "Control", key)
                modifierButton(.option, "⌥", "Option", key)
                modifierButton(.shift, "⇧", "Shift", key)
                modifierButton(.command, "⌘", "Command", key)
            }
        }
    }

    private func modifierButton(_ modifier: Action.Modifiers,
                                _ symbol: String,
                                _ name: String,
                                _ key: DeviceMap.Key) -> some View {
        let isOn = modifiers(of: key).contains(modifier)
        return Button {
            var updated = modifiers(of: key)
            if updated.contains(modifier) { updated.remove(modifier) } else { updated.insert(modifier) }
            if showsNoKey(key) {
                guard let noKey = Action.modifiersOnly(updated) else { return }
                noKeyPending = false
                write(noKey, key)
                return
            }
            write(action(keepingKindOf: key, modifiers: updated), key)
        } label: {
            VStack(spacing: 1) {
                Text(symbol).font(.system(size: Metrics.modifierSymbolFontSize))
                Text(name)
                    .font(.system(size: Metrics.modifierNameFontSize))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Metrics.modifierButtonHeight)
            .background {
                if isOn {
                    InkTintedBackground(ink: ink,
                                        tint: Metrics.inkTintEnabled,
                                        radius: Theme.rowRadius,
                                        outline: ink)
                } else {
                    RoundedRectangle(cornerRadius: Theme.rowRadius)
                        .fill(Theme.cardButtonBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.rowRadius)
                                .strokeBorder(Theme.controlOutline, lineWidth: 1)
                        )
                }
            }
            .foregroundStyle(isOn ? Color.white : Theme.secondaryText)
        }
        .buttonStyle(.plain)
    }

    private func action(keepingKindOf key: DeviceMap.Key,
                        modifiers: Action.Modifiers) -> Action? {
        guard let current = action(for: key) else { return nil }
        switch current {
        case .keystroke(let code, _): return .keystroke(keyCode: code, modifiers: modifiers)
        case .mouseButton(let button, _): return .mouseButton(button: button, modifiers: modifiers)
        default: return current
        }
    }

    private func recordControl(title: String, systemImage: String,
                               start: @escaping () -> Void) -> some View {
        let recording = recorder.isRecording
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                if recorder.isRecording { recorder.cancel() } else { start() }
            } label: {
                HStack(spacing: Metrics.recordIconSpacing) {
                    Image(systemName: recording ? "record.circle.fill" : systemImage)
                        .foregroundStyle(recording ? Color.white : ink)
                    Text(recording ? String(localized: "Press Key Combination") : title)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PanelButtonStyle(height: Metrics.editorActionHeight,
                                          radius: Theme.rowRadius,
                                          weight: .medium,
                                          tone: .record(ink: ink,
                                                       accent: accent,
                                                       recording: recording)))

            if recording {
                Text(String(localized: "Remapping is paused until recording ends. Press Esc to cancel."))
                    .font(.system(size: Metrics.recordNoteFontSize))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func record(_ key: DeviceMap.Key,
                        apply: @escaping (CGKeyCode, Action.Modifiers, UUID, BindingLayer) -> Void) {
        guard let profileId = coordinator.resolvedProfile?.id else { return }
        let layer = coordinator.editingLayer
        let coordinator = self.coordinator
        let selection = self.selection
        coordinator.beginRecordingPause()
        recorder.start(
            capture: { code, modifiers in
                guard coordinator.resolvedProfile?.id == profileId,
                      selection.selected == key.name,
                      coordinator.editingLayer == layer else { return }
                apply(code, modifiers, profileId, layer)
            },
            finish: {
                coordinator.endRecordingPause()
            }
        )
    }

    private func profilePicker(_ key: DeviceMap.Key) -> some View {
        let selected = switchTarget(key)
        let current = selected ?? defaultSwitchTarget
        return VStack(alignment: .leading, spacing: Metrics.editorSpacing) {
            field(String(localized: "Switch To")) {
                DropdownField(height: Metrics.editorFieldHeight) {
                    Text(profileTitle(current))
                } content: {
                    ForEach(coordinator.store.profiles) { profile in
                        MenuChoice(profile.name,
                                   isSelected: current == profile.id) {
                            write(.profileSwitch(profileId: profile.id), key)
                        }
                    }
                }
            }
            if let selected, !coordinator.store.profiles.contains(where: { $0.id == selected }) {
                note(String(localized: "The profile this key switches to was deleted. Choose another. Right now, the key does nothing."))
            }
        }
    }

    private func profileTitle(_ id: UUID?) -> String {
        guard let id else { return "" }
        return coordinator.store.profiles.first { $0.id == id }?.name
            ?? String(localized: "(no longer exists)")
    }

    private func switchTarget(_ key: DeviceMap.Key) -> UUID? {
        if case .profileSwitch(let id)? = action(for: key) { return id }
        return nil
    }

    private func launchAppEditor(_ key: DeviceMap.Key) -> some View {
        VStack(alignment: .leading, spacing: Metrics.editorSpacing) {
            field(String(localized: "App")) {
                Text(appTitle(key))
                    .font(.system(size: Metrics.fieldFontSize))
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Button(String(localized: "Choose Another…")) {
                guard let bundleId = chooseApplication() else { return }
                write(.launchApp(bundleId: bundleId), key)
            }
            .buttonStyle(PanelButtonStyle())
        }
    }

    private func appTitle(_ key: DeviceMap.Key) -> String {
        guard case .launchApp(let id)? = action(for: key) else {
            return String(localized: "disabled")
        }
        return DisplayNames.appName(forBundleId: id)
            ?? String(localized: "app not found (\(id))")
    }

    private func chooseApplication() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "Choose")

        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard let bundleId = Bundle(url: url)?.bundleIdentifier else {
            let alert = NSAlert()
            alert.messageText = String(localized: "This app has no bundle identifier")
            alert.informativeText = String(localized: "The binding stores the app’s bundle identifier, and this app has none. Choose another app.")
            alert.runModal()
            return nil
        }
        DisplayNames.rememberApplication(at: url, bundleId: bundleId)
        return bundleId
    }

    private struct Keystroke {
        let code: CGKeyCode
        let modifiers: Action.Modifiers
    }

    private func keystroke(_ key: DeviceMap.Key) -> Keystroke {
        if case .keystroke(let code, let modifiers)? = action(for: key) {
            return Keystroke(code: code, modifiers: modifiers)
        }
        if case .sequence(let steps)? = action(for: key), let first = steps.first {
            return Keystroke(code: first.keyCode, modifiers: first.modifiers)
        }
        if case .keystroke(let code, _)? = KeyAssignment.factoryAction(for: key) {
            return Keystroke(code: code, modifiers: [])
        }
        return Keystroke(code: 0, modifiers: [])
    }

    private func write(_ action: Action?, _ key: DeviceMap.Key) {
        guard selection.selected == key.name else { return }
        guard let profileId = coordinator.resolvedProfile?.id else { return }
        coordinator.editDraft(action, for: key.name, in: profileId, layer: layer)
    }

    private func field<Content: View>(_ caption: String,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metrics.editorFieldCaptionSpacing) {
            Text(caption)
                .font(.system(size: Metrics.editorFieldCaptionFontSize, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}
