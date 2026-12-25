import AppKit
import SwiftUI

struct MacroTabView: View {
    @ObservedObject var coordinator: WindowModel
    let accent: Color
    let ink: Color

    @StateObject private var recorder = KeystrokeRecorder()

    @StateObject private var macroRecorder = MacroRecorder()

    private var delayKind: Binding<MacroRecordingSettings.DelayMode> {
        Binding(
            get: { coordinator.macroRecording.delayMode },
            set: { mode in updateSettings { $0.delayMode = mode } }
        )
    }

    private func updateSettings(_ change: (inout MacroRecordingSettings) -> Void) {
        var settings = coordinator.macroRecording
        change(&settings)
        coordinator.setMacroRecording(settings)
    }

    @FocusState private var nameFieldFocused: Bool

    @FocusState private var searchFocused: Bool

    @FocusState private var focusedDelayField: DelayFieldFocus?

    private enum DelayFieldFocus: Hashable {
        case toolbarFixed, toolbarMin, toolbarMax
        case stepFixed(Int), stepMin(Int), stepMax(Int)
    }

    @FocusState private var stepListFocused: Bool

    @State private var selectionAnchor: Int?

    @State private var hoveredRow: Int?

    @State private var stepDrag: StepDrag?

    private struct StepDrag {
        var indices: IndexSet
        var y: CGFloat
        var icon: String
        var summary: String
    }

    private static let stepListSpace = "MacroStepList"

    private var isReadOnly: Bool { coordinator.store.isReadOnly }

    var body: some View {
        HStack(spacing: 0) {
            library
                .frame(width: Metrics.keyListWidth)
                .background(Theme.menuBackground)
                .overlay(alignment: .trailing) { columnSeparator }
            editor
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Theme.menuBackground)
        }
        .environment(\.ink, ink)
        .environment(\.accent, accent)
        .onAppear {
            let recorder = self.recorder
            let macroRecorder = self.macroRecorder
            coordinator.macroRecorderCancel = {
                recorder.cancel()
                macroRecorder.cancel()
            }
        }
        .onDisappear {
            coordinator.macroRecorderCancel = nil
            stopRecordings()
        }
        .onChange(of: coordinator.macroDraft?.id) { _, _ in
            selectionAnchor = nil
            hoveredRow = nil
            stepDrag = nil
            stopRecordings()
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Metrics.macroLibrarySpacing) {
                searchField

                HStack(spacing: Metrics.effectButtonSpacing) {
                    libraryButton("plus", help: String(localized: "New Macro")) {
                        newMacro()
                    }
                    .disabled(isReadOnly || macroRecorder.isRecording)

                    libraryButton("minus", help: String(localized: "Delete Macro")) {
                        deleteCurrentMacro()
                    }
                    .disabled(isReadOnly || coordinator.macroDraft == nil
                                || macroRecorder.isRecording)

                    libraryButton("plus.square.on.square",
                                  help: String(localized: "Duplicate Macro")) {
                        duplicateCurrentMacro()
                    }
                    .disabled(isReadOnly || coordinator.macroDraft?.original == nil
                                || macroRecorder.isRecording)

                    libraryButton("pencil", help: String(localized: "Rename Macro")) {
                        renameCurrentMacro()
                    }
                    .disabled(isReadOnly || coordinator.macroDraft == nil
                                || macroRecorder.isRecording)
                }

                ScrollView {
                    LazyVGrid(columns: Self.libraryColumns,
                              spacing: Metrics.effectButtonSpacing) {
                        ForEach(libraryMacros) { macro in
                            card(macro)
                        }
                    }
                    .padding(Metrics.effectChoiceGlowInset)
                }
                .padding(-Metrics.effectChoiceGlowInset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, Metrics.macroLibraryPaddingH)
            .padding(.top, Metrics.macroLibraryPaddingTop)

            VStack(alignment: .leading,
                   spacing: Metrics.macroLibraryFooterNoteSpacing) {
                Toggle(isOn: interruptionBinding) {
                    Text(String(localized: "Any Tartarus key interrupts a macro"))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(AutoSwitchToggleStyle())
                .disabled(isReadOnly || macroRecorder.isRecording)
                Text(String(localized: "The pressed key stops the playing macro and does its own binding."))
                    .font(.system(size: Metrics.macroLibraryNoteFontSize))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.macroLibraryPaddingH)
            .padding(.top, Metrics.macroLibraryFooterPaddingTop)
            .padding(.bottom, Metrics.macroLibraryFooterPaddingBottom)
            .overlay(alignment: .top) { separator }
        }
    }

    private var searchField: some View {
        TextField(String(localized: "Search"), text: $coordinator.macroQuery)
            .numberField(ink: ink, isFocused: searchFocused,
                         height: Metrics.macroSearchHeight,
                         font: .system(size: Metrics.fieldFontSize),
                         paddingLeading: Metrics.macroSearchLeadingPadding) { searchFocused = true }
            .focused($searchFocused)
            .overlay(alignment: .leading) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: Metrics.macroSearchIconSize))
                    .foregroundStyle(Theme.mutedText)
                    .frame(width: Metrics.macroSearchIconSize,
                           height: Metrics.macroSearchIconSize)
                    .padding(.leading, Metrics.macroSearchIconLeading)
                    .allowsHitTesting(false)
            }
    }

    private var interruptionBinding: Binding<Bool> {
        Binding(
            get: {
                let value = coordinator.macroInterruption
                return value.enabled && value.mode == .any
            },
            set: { _ = coordinator.setMacroInterruptionEnabled($0) }
        )
    }

    private func libraryButton(_ systemName: String, help: String,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: Metrics.panelIconButtonWidth,
                       height: Metrics.buttonHeight)
        }
        .buttonStyle(PanelButtonStyle(height: Metrics.buttonHeight,
                                      paddingH: 0,
                                      hoverLightens: true))
        .help(help)
    }

    private static let libraryColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: Metrics.effectButtonSpacing),
        count: Metrics.macroLibraryColumnCount)

    private var libraryMacros: [Macro] {
        var result = MacroLibrary.filtered(coordinator.store.macros,
                                           query: coordinator.macroQuery)
        if let draft = coordinator.macroDraft, draft.original == nil {
            result.removeAll { $0.id == draft.id }
            result.insert(draft.macro, at: 0)
        }
        return result
    }

    private func card(_ macro: Macro) -> some View {
        let isPending = isPendingDraft(macro)
        return cardButton(macro)
            .contextMenu {
                Button(String(localized: "Rename")) { renameInEditor(macro) }
                    .disabled(isReadOnly)
                Button(String(localized: "Duplicate")) { duplicate(macro) }
                    .disabled(isReadOnly || isPending)
                Button(String(localized: "Delete")) {
                    if isPending {
                        deleteCurrentMacro()
                    } else {
                        delete(macro)
                    }
                }
                .disabled(isReadOnly)
            }
    }

    private func isPendingDraft(_ macro: Macro) -> Bool {
        guard let draft = coordinator.macroDraft else { return false }
        return draft.id == macro.id && draft.original == nil
    }

    private func cardButton(_ macro: Macro) -> some View {
        let isOpen = coordinator.macroDraft?.id == macro.id
        return Button { open(macro) } label: {
            Text(macro.name)
                .font(.system(size: Metrics.effectChoiceFontSize))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity,
                       minHeight: Metrics.macroLibraryCardContentMinHeight)
                .padding(.horizontal, Metrics.macroLibraryCardPaddingH)
                .padding(.vertical, Metrics.macroLibraryCardPaddingV)
        }
        .buttonStyle(EffectButtonStyle(selected: isOpen))
    }

    private func newMacro() {
        stopRecordings()
        guard coordinator.confirmMacroChange() else { return }
        coordinator.beginNewMacroEditor()
    }

    private func open(_ macro: Macro) {
        guard coordinator.macroDraft?.id != macro.id else { return }
        stopRecordings()
        guard coordinator.confirmMacroChange() else { return }
        coordinator.openMacro(id: macro.id)
    }

    private func deleteCurrentMacro() {
        guard let draft = coordinator.macroDraft else { return }
        stopRecordings()
        if let original = draft.original {
            delete(original)
        } else {
            coordinator.discardMacroDraft()
        }
    }

    private func duplicateCurrentMacro() {
        guard let original = coordinator.macroDraft?.original else { return }
        duplicate(original)
    }

    private func renameCurrentMacro() {
        guard coordinator.macroDraft != nil else { return }
        stopRecordings()
        focusNameField()
    }

    private func renameInEditor(_ macro: Macro) {
        stopRecordings()
        open(macro)
        guard coordinator.macroDraft?.id == macro.id else { return }
        focusNameField()
    }

    private func duplicate(_ macro: Macro) {
        _ = coordinator.duplicateMacro(id: macro.id)
    }

    private func delete(_ macro: Macro) {
        stopRecordings()
        let usedBy = references(to: macro.id)
        let alert = NSAlert()
        alert.messageText = String(localized: "Delete macro “\(macro.name)”?")
        alert.alertStyle = .warning
        if usedBy.isEmpty {
            alert.informativeText = String(localized: "The macro will be deleted from the library.")
        } else {
            let lines = usedBy.map { reference -> String in
                var line = "\(reference.profileName) · \(reference.keyName)"
                if reference.hypershift {
                    line += " · " + String(localized: "Hypershift")
                }
                return line
            }
            alert.informativeText = String(localized: "It is used by:\n\(lines.joined(separator: "\n"))\n\nBindings that use it will be DISABLED.")
        }
        alert.addButton(withTitle: String(localized: "Delete"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.buttons.last?.keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if !coordinator.deleteMacro(id: macro.id) {
            reportFailure()
        }
    }

    private func references(to id: UUID) -> [MacroReference] {
        let all = MacroLibrary.references(to: id, in: coordinator.store.profiles)
            + MacroLibrary.references(to: id, in: coordinator.store.savedProfiles)
        return all.reduce(into: []) { result, reference in
            let isDuplicate = result.contains {
                $0.profileId == reference.profileId
                    && $0.keyName == reference.keyName
                    && $0.hypershift == reference.hypershift
            }
            if !isDuplicate { result.append(reference) }
        }
    }

    @ViewBuilder
    private var editor: some View {
        if isReadOnly {
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Editing is disabled"))
                    .lightingCardTitle()
                Text(String(localized: "The profiles file could not be read at launch, so writing is blocked to avoid losing the existing file. The editor and profile actions are unavailable in this session."))
                    .lightingNote()
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Metrics.macroEditorPaddingH)
            .padding(.vertical, Metrics.macroEmptyPaddingV)
        } else if let draft = coordinator.macroDraft {
            draftEditor(draft)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Open a macro on the left or create a new one."))
                    .lightingNote()
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.macroEditorPaddingH)
            .padding(.vertical, Metrics.macroEmptyPaddingV)
        }
    }

    private func draftEditor(_ draft: WindowModel.MacroDraft) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(draft)
            stepToolbar(draft)
            stepList(draft)
        }
    }

    private func header(_ draft: WindowModel.MacroDraft) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField(String(localized: "Macro name"), text: nameBinding)
                .numberField(ink: ink, isFocused: nameFieldFocused,
                             height: Metrics.macroNameFieldHeight,
                             font: .system(size: Metrics.macroNameFontSize,
                                           weight: .semibold),
                             paddingLeading: Metrics.macroNameFieldPaddingH,
                             paddingTrailing: Metrics.macroNameFieldPaddingH) { nameFieldFocused = true }
                .focused($nameFieldFocused)
                .frame(maxWidth: Metrics.macroNameFieldMaxWidth,
                       alignment: .leading)
                .onExitCommand { cancelNameEditing() }

            if let error = nameError {
                Text(error)
                    .font(.system(size: Metrics.macroNameErrorFontSize))
                    .foregroundStyle(Theme.warning)
                    .padding(.top, Metrics.macroNameErrorSpacing)
            }

            HStack(spacing: Metrics.macroLineSpacing) {
                Button(String(localized: "Select All")) {
                    coordinator.macroSelection =
                        IndexSet(integersIn: 0..<draft.steps.count)
                    selectionAnchor = nil
                    stepListFocused = true
                }
                .buttonStyle(PanelButtonStyle(hoverLightens: true))
                .disabled(draft.steps.isEmpty)

                Text("\(String(localized: "Total duration")): \(durationText(draft))")
                    .font(.system(size: Metrics.macroDurationFontSize).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)

                Spacer(minLength: 0)

                Button { coordinator.undoMacroEdit() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .frame(width: Metrics.panelIconButtonWidth,
                               height: Metrics.buttonHeight)
                }
                .buttonStyle(PanelButtonStyle(height: Metrics.buttonHeight,
                                              paddingH: 0,
                                              hoverLightens: true))
                .disabled(!coordinator.macroCanUndo || macroRecorder.isRecording)
                .keyboardShortcut("z", modifiers: .command)
                .help(String(localized: "Undo"))

                Button { coordinator.redoMacroEdit() } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .frame(width: Metrics.panelIconButtonWidth,
                               height: Metrics.buttonHeight)
                }
                .buttonStyle(PanelButtonStyle(height: Metrics.buttonHeight,
                                              paddingH: 0,
                                              hoverLightens: true))
                .disabled(!coordinator.macroCanRedo || macroRecorder.isRecording)
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .help(String(localized: "Redo"))

                Button(String(localized: "Save Macro")) { save() }
                    .buttonStyle(PanelButtonStyle(tone: .accent(ink), hoverLightens: true))
                    .disabled(!draft.isDirty || nameError != nil
                                || macroRecorder.isRecording)
            }
            .padding(.top, Metrics.macroHeaderLineSpacing)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Metrics.macroEditorPaddingH)
        .padding(.top, Metrics.macroHeaderPaddingTop)
        .padding(.bottom, Metrics.macroHeaderPaddingBottom)
        .onAppear { focusNewMacroName() }
        .onChange(of: draft.id) { _, _ in focusNewMacroName() }
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: { coordinator.macroDraft?.name ?? "" },
            set: { coordinator.setMacroDraftName($0) }
        )
    }

    private var nameError: String? { coordinator.macroDraftNameError }

    private func focusNewMacroName() {
        guard let draft = coordinator.macroDraft, draft.original == nil else { return }
        focusNameField()
    }

    private func focusNameField() {
        nameFieldFocused = false
        Task { @MainActor in nameFieldFocused = true }
    }

    private func cancelNameEditing() {
        guard let draft = coordinator.macroDraft else { return }
        if let original = draft.original {
            coordinator.setMacroDraftName(original.name)
            nameFieldFocused = false
        } else {
            stopRecordings()
            coordinator.discardMacroDraft()
        }
    }

    private func stepToolbar(_ draft: WindowModel.MacroDraft) -> some View {
        VStack(alignment: .leading, spacing: Metrics.macroToolbarLineSpacing) {
            recordingRow

            HStack(spacing: Metrics.macroLineSpacing) {
                addMenu
                Spacer(minLength: 0)

                Button(String(localized: "Duplicate Selected")) {
                    coordinator.duplicateMacroSteps(coordinator.macroSelection)
                }
                .buttonStyle(PanelButtonStyle(hoverLightens: true))
                .disabled(coordinator.macroSelection.isEmpty
                            || macroRecorder.isRecording)

                Button(String(localized: "Delete Selected")) {
                    coordinator.removeMacroSteps(coordinator.macroSelection)
                }
                .buttonStyle(PanelButtonStyle(hoverLightens: true))
                .disabled(coordinator.macroSelection.isEmpty
                            || macroRecorder.isRecording)
            }

            if macroRecorder.isRecording {
                messageText(String(localized: "Recording - press keys and mouse buttons. Remapping is paused. Click Stop to finish."))
            } else if recorder.isRecording {
                messageText(String(localized: "Remapping is paused until recording ends. Press Esc to cancel."))
            } else if draft.steps.isEmpty {
                messageText(String(localized: "This macro is empty. Add steps."))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Metrics.macroEditorPaddingH)
        .padding(.vertical, Metrics.macroToolbarPaddingV)
        .overlay(alignment: .top) { separator }
    }

    private var addMenu: some View {
        Menu {
            Button(String(localized: "Key")) { recordKeystroke() }
            Menu(String(localized: "Mouse Button")) {
                ForEach(Action.MouseButton.allCases, id: \.self) { button in
                    Button(button.label) {
                        insert(MacroEditing.clickSteps(button: button))
                    }
                }
            }
            Button(String(localized: "Delay")) {
                insert([.delay(ms: Timings.macroDefaultDelayMs)])
            }
            Button(String(localized: "Random Delay")) {
                insert([.randomDelay(
                    minMs: Timings.macroDefaultRandomDelayMs.lowerBound,
                    maxMs: Timings.macroDefaultRandomDelayMs.upperBound)])
            }
        } label: {
            HStack(spacing: Metrics.panelButtonIconSpacing) {
                Text(String(localized: "Add"))
                Image(systemName: "chevron.down")
                    .font(.system(size: Metrics.fieldArrowSize, weight: .semibold))
            }
        }
        .menuStyle(.button)
        .buttonStyle(PanelButtonStyle(dimsWhenPressed: false, hoverLightens: true))
        .menuIndicator(.hidden)
        .fixedSize()
        .labelStyle(.titleAndIcon)
        .disabled(macroRecorder.isRecording)
    }

    private func messageText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: Metrics.macroMessageFontSize))
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var recordingRow: some View {
        HStack(spacing: Metrics.macroLineSpacing) {
            Button { toggleRecording() } label: {
                HStack(spacing: Metrics.recordIconSpacing) {
                    recordingIndicator
                    Text(macroRecorder.isRecording
                            ? String(localized: "Stop")
                            : String(localized: "Record"))
                }
            }
            .buttonStyle(PanelButtonStyle(height: Metrics.macroRecordButtonHeight,
                                          radius: Theme.rowRadius,
                                          paddingH: Metrics.macroRecordPaddingH,
                                          weight: .medium,
                                          tone: .record(ink: ink,
                                                       accent: accent,
                                                       recording: macroRecorder.isRecording)))
            .disabled(coordinator.macroDraft == nil || isReadOnly)

            Text(String(localized: "Delays:"))
                .font(.system(size: Metrics.fieldFontSize))
                .foregroundStyle(Theme.primaryText)

            DropdownField(height: Metrics.barFieldHeight) {
                Text(delayKind.wrappedValue.label)
            } content: {
                ForEach(MacroRecordingSettings.DelayMode.allCases) { kind in
                    MenuChoice(kind.label,
                               isSelected: kind == delayKind.wrappedValue) {
                        delayKind.wrappedValue = kind
                    }
                }
            }
            .frame(width: Metrics.macroDelayModeWidth)
            .disabled(macroRecorder.isRecording)

            switch coordinator.macroRecording.delayMode {
            case .recorded, .none:
                EmptyView()
            case .fixed:
                delayTextField(value: seconds(coordinator.macroRecording.fixedMs) { value in
                    updateSettings { $0.fixedMs = value }
                }, width: Metrics.macroToolbarDelayFieldWidth,
                   focus: .toolbarFixed)
                    .disabled(macroRecorder.isRecording)
            case .random:
                HStack(spacing: Metrics.macroStepRowValueSpacing) {
                    delayTextField(value: seconds(coordinator.macroRecording.randomMinMs) { value in
                        updateSettings { $0.randomMinMs = value }
                    }, width: Metrics.macroToolbarDelayFieldWidth,
                       focus: .toolbarMin)
                    Text("-").foregroundStyle(Theme.mutedText)
                    delayTextField(value: seconds(coordinator.macroRecording.randomMaxMs) { value in
                        updateSettings { $0.randomMaxMs = value }
                    }, width: Metrics.macroToolbarDelayFieldWidth,
                       focus: .toolbarMax)
                }
                .disabled(macroRecorder.isRecording)
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var recordingIndicator: some View {
        if macroRecorder.isRecording {
            Rectangle()
                .fill(Color.white)
                .frame(width: Metrics.macroRecordStopSize,
                       height: Metrics.macroRecordStopSize)
        } else {
            Image(systemName: "record.circle")
                .foregroundStyle(ink)
        }
    }

    private var delayMode: MacroRecordingDelayMode {
        let settings = coordinator.macroRecording
        switch settings.delayMode {
        case .recorded: return .recorded
        case .fixed: return .fixed(ms: settings.fixedMs)
        case .random: return .random(minMs: settings.randomMinMs, maxMs: settings.randomMaxMs)
        case .none: return .none
        }
    }

    private func toggleRecording() {
        if macroRecorder.isRecording {
            macroRecorder.stop()
            return
        }
        guard coordinator.macroDraft != nil else { return }
        recorder.cancel()
        let coordinator = self.coordinator
        guard let draftID = coordinator.macroDraft?.id else { return }
        coordinator.beginRecordingPause()
        coordinator.beginMacroRecordingGroup()
        macroRecorder.start(
            mode: delayMode,
            append: { steps in
                guard coordinator.macroDraft?.id == draftID else { return }
                coordinator.insertMacroSteps(steps)
            },
            finish: {
                coordinator.endMacroRecordingGroup()
                coordinator.endRecordingPause()
            })
    }

    private func stopRecordings() {
        recorder.cancel()
        macroRecorder.cancel()
    }

    private func stepList(_ draft: WindowModel.MacroDraft) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                stepRows(draft)
                    .padding(Metrics.macroStepListPadding)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .focusable()
            .focusEffectDisabled()
            .focused($stepListFocused)
            .onKeyPress(keys: [KeyEquivalent("\u{7F}"), .deleteForward]) { _ in
                deleteSelectedSteps()
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.blockRadius))
            .background(
                RoundedRectangle(cornerRadius: Theme.blockRadius)
                    .fill(Theme.sideCardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.blockRadius)
                    .strokeBorder(Theme.cardOutline,
                                  lineWidth: Metrics.sideCardOutlineWidth)
            )
            .onChange(of: draft.steps.count) { _, _ in
                guard macroRecorder.isRecording,
                      let last = coordinator.macroSelection.max() else { return }
                proxy.scrollTo(last, anchor: .bottom)
            }
        }
        .padding(.horizontal, Metrics.macroEditorPaddingH)
        .padding(.bottom, Metrics.macroEditorBottomPadding)
    }

    private func stepRows(_ draft: WindowModel.MacroDraft) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(draft.steps.enumerated()), id: \.offset) { index, step in
                stepRow(index: index, step: step)
            }
        }
        .coordinateSpace(.named(Self.stepListSpace))
        .overlay(alignment: .topLeading) { dragFeedback(draft) }
    }

    private func deleteSelectedSteps() -> KeyPress.Result {
        guard focusedDelayField == nil, !macroRecorder.isRecording,
              !coordinator.macroSelection.isEmpty else { return .ignored }
        coordinator.removeMacroSteps(coordinator.macroSelection)
        return .handled
    }

    private func stepRow(index: Int, step: MacroStep) -> some View {
        HStack(spacing: Metrics.macroStepRowSpacing) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(Theme.macroStepHandle)
                .frame(width: Metrics.macroStepHandleWidth)
                .contentShape(Rectangle())
                .onTapGesture { clickRow(index) }
                .gesture(stepDragGesture(index: index, step: step))

            Toggle("", isOn: selectionToggle(index))
                .toggleStyle(MacroCheckboxToggleStyle())
                .labelsHidden()

            Image(systemName: icon(step))
                .frame(width: Metrics.macroStepIconWidth)
                .foregroundStyle(Theme.secondaryText)
                .contentShape(Rectangle())
                .onTapGesture { clickRow(index) }
                .gesture(stepDragGesture(index: index, step: step))

            valueView(step, index: index)
                .font(.system(size: Metrics.macroStepValueFontSize))
                .foregroundStyle(Theme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button { coordinator.duplicateMacroSteps(IndexSet(integer: index)) } label: {
                Image(systemName: "plus.square.on.square")
            }
            .buttonStyle(MacroStepActionButtonStyle())
            .help(String(localized: "Duplicate"))

            Button { coordinator.removeMacroSteps(IndexSet(integer: index)) } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(MacroStepActionButtonStyle())
            .help(String(localized: "Delete"))
        }
        .padding(.horizontal, Metrics.macroStepRowPaddingH)
        .frame(height: Metrics.macroStepRowHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius)
                .fill(rowBackground(index))
        )
        .opacity(isDragged(index) ? Metrics.macroDragSourceOpacity : 1)
        .onHover { inside in
            if inside {
                hoveredRow = index
            } else if hoveredRow == index {
                hoveredRow = nil
            }
        }
    }

    private func rowBackground(_ index: Int) -> Color {
        if coordinator.macroSelection.contains(index) { return Theme.rowSelected }
        if hoveredRow == index { return Theme.rowHover }
        return .clear
    }

    private func isDragged(_ index: Int) -> Bool {
        stepDrag?.indices.contains(index) ?? false
    }

    private func selectionToggle(_ index: Int) -> Binding<Bool> {
        Binding(
            get: { coordinator.macroSelection.contains(index) },
            set: { selected in
                if selected {
                    coordinator.macroSelection.insert(index)
                } else {
                    coordinator.macroSelection.remove(index)
                }
            }
        )
    }

    private func icon(_ step: MacroStep) -> String {
        switch step {
        case .keyDown, .keyUp: return "keyboard"
        case .mouseDown, .mouseUp: return "computermouse"
        case .delay: return "clock"
        case .randomDelay: return "dice"
        }
    }

    private func summary(_ step: MacroStep) -> String {
        switch step {
        case .keyDown(let code):
            return "\(KeyNames.symbol(for: code)) ↓"
        case .keyUp(let code):
            return "\(KeyNames.symbol(for: code)) ↑"
        case .mouseDown(let button):
            return "\(button.label) ↓"
        case .mouseUp(let button):
            return "\(button.label) ↑"
        case .delay(let ms):
            return secondsLabel(secondsText(ms))
        case .randomDelay(let minMs, let maxMs):
            return secondsLabel("\(secondsText(minMs))-\(secondsText(maxMs))")
        }
    }

    @ViewBuilder
    private func valueView(_ step: MacroStep, index: Int) -> some View {
        switch step {
        case .keyDown(let code):
            keyValue(KeyNames.symbol(for: code), arrow: "↓", index: index, step: step)
        case .keyUp(let code):
            keyValue(KeyNames.symbol(for: code), arrow: "↑", index: index, step: step)
        case .mouseDown(let button):
            keyValue(button.label, arrow: "↓", index: index, step: step)
        case .mouseUp(let button):
            keyValue(button.label, arrow: "↑", index: index, step: step)
        case .delay(let ms):
            HStack(spacing: Metrics.macroStepRowValueSpacing) {
                delayTextField(
                    value: seconds(ms) { coordinator.setMacroDelay(at: index, ms: $0) },
                    width: Metrics.macroDelayFieldWidth,
                    focus: .stepFixed(index))
                clickFiller(index: index)
            }
        case .randomDelay(let minMs, let maxMs):
            HStack(spacing: Metrics.macroStepRowValueSpacing) {
                delayTextField(
                    value: seconds(minMs) {
                        coordinator.setMacroRandomDelay(at: index, minMs: $0, maxMs: maxMs)
                    },
                    width: Metrics.macroRandomDelayFieldWidth,
                    focus: .stepMin(index))
                Text("-").foregroundStyle(Theme.mutedText)
                delayTextField(
                    value: seconds(maxMs) {
                        coordinator.setMacroRandomDelay(at: index, minMs: minMs, maxMs: $0)
                    },
                    width: Metrics.macroRandomDelayFieldWidth,
                    focus: .stepMax(index))
                clickFiller(index: index)
            }
        }
    }

    private func keyValue(_ label: String, arrow: String, index: Int,
                          step: MacroStep) -> some View {
        HStack(spacing: Metrics.macroStepRowValueSpacing) {
            KeycapView(text: label, size: .step)
            Text(arrow)
                .font(.system(size: Metrics.macroStepValueFontSize))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { clickRow(index) }
        .gesture(stepDragGesture(index: index, step: step))
    }

    private func clickFiller(index: Int) -> some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { clickRow(index) }
    }

    private func delayTextField(value: Binding<Double>, width: CGFloat,
                                focus: DelayFieldFocus) -> some View {
        TextField("", value: value,
                  format: .number.precision(.fractionLength(3)))
            .numberField(ink: ink, isFocused: focusedDelayField == focus) { focusedDelayField = focus }
            .focused($focusedDelayField, equals: focus)
            .frame(width: width)
    }

    private func seconds(_ ms: Int, set: @escaping (Int) -> Void) -> Binding<Double> {
        Binding(
            get: { Double(ms) / 1000 },
            set: { set(Int(($0 * 1000).rounded())) }
        )
    }

    private func secondsText(_ ms: Int) -> String {
        String(format: "%.3f", locale: .current, Double(ms) / 1000)
    }

    private func secondsLabel(_ value: String) -> String {
        String(format: String(localized: "%@ s"), value)
    }

    private func durationText(_ draft: WindowModel.MacroDraft) -> String {
        let total = MacroEditing.totalDuration(draft.steps)
        guard total.minMs != total.maxMs else { return secondsLabel(secondsText(total.minMs)) }
        return secondsLabel("\(secondsText(total.minMs))-\(secondsText(total.maxMs))")
    }

    private func clickRow(_ index: Int) {
        stepListFocused = true
        let result = MacroEditing.clickSelection(
            current: coordinator.macroSelection,
            anchor: selectionAnchor,
            clicked: index,
            command: NSEvent.modifierFlags.contains(.command),
            shift: NSEvent.modifierFlags.contains(.shift))
        coordinator.macroSelection = result.selection
        selectionAnchor = result.anchor
    }

    private func stepDragGesture(index: Int, step: MacroStep) -> some Gesture {
        DragGesture(minimumDistance: Metrics.macroDragMinDistance,
                    coordinateSpace: .named(Self.stepListSpace))
            .onChanged { value in
                updateDrag(index: index, step: step, y: value.location.y)
            }
            .onEnded { value in
                endDrag(y: value.location.y)
            }
    }

    private func updateDrag(index: Int, step: MacroStep, y: CGFloat) {
        if var drag = stepDrag {
            drag.y = y
            stepDrag = drag
            return
        }
        var indices = coordinator.macroSelection
        if !indices.contains(index) {
            indices = IndexSet(integer: index)
            coordinator.macroSelection = indices
            selectionAnchor = index
        }
        let label = indices.count > 1
            ? String(localized: "\(indices.count) steps")
            : summary(step)
        stepDrag = StepDrag(indices: indices, y: y,
                            icon: icon(step), summary: label)
    }

    private func endDrag(y: CGFloat) {
        defer { stepDrag = nil }
        guard let drag = stepDrag, let draft = coordinator.macroDraft else { return }
        let destination = MacroEditing.dropDestination(
            y: y, rowHeight: Metrics.macroStepRowHeight, count: draft.steps.count)
        guard MacroEditing.moving(drag.indices, to: destination,
                                  in: draft.steps) != draft.steps else { return }
        coordinator.moveMacroSteps(drag.indices, to: destination)
        selectionAnchor = nil
    }

    @ViewBuilder
    private func dragFeedback(_ draft: WindowModel.MacroDraft) -> some View {
        if let drag = stepDrag {
            let count = draft.steps.count
            let contentHeight = CGFloat(count) * Metrics.macroStepRowHeight
            let destination = MacroEditing.dropDestination(
                y: drag.y, rowHeight: Metrics.macroStepRowHeight, count: count)
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(ink)
                    .frame(height: Metrics.macroDropLineWidth)
                    .shadow(color: accent, radius: Metrics.macroDropLineGlowRadius)
                    .offset(y: dropLineY(destination: destination,
                                         contentHeight: contentHeight))

                HStack(spacing: Metrics.macroDragPlateSpacing) {
                    Image(systemName: drag.icon)
                    Text(drag.summary)
                        .lineLimit(1)
                }
                .font(.system(size: Metrics.macroDragPlateFontSize))
                .foregroundStyle(Theme.primaryText)
                .padding(.horizontal, Metrics.macroDragPlatePaddingH)
                .frame(height: Metrics.macroDragPlateHeight)
                .background(
                    RoundedRectangle(cornerRadius: Theme.smallRadius)
                        .fill(Theme.cardButtonBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.smallRadius)
                                .strokeBorder(Theme.macroDragPlateOutline,
                                              lineWidth: Metrics.buttonOutlineWidth)
                        )
                        .shadow(color: Theme.macroDragPlateShadow,
                                radius: Metrics.macroDragPlateShadowRadius,
                                y: Metrics.macroDragPlateShadowOffset)
                )
                .offset(x: Metrics.macroDragPlateLeading - Metrics.macroStepListPadding,
                        y: plateY(drag.y, contentHeight: contentHeight))
            }
            .allowsHitTesting(false)
        }
    }

    private func dropLineY(destination: Int, contentHeight: CGFloat) -> CGFloat {
        let raw = CGFloat(destination) * Metrics.macroStepRowHeight
            - Metrics.macroDropLineWidth / 2
        return min(max(raw, 0), max(contentHeight - Metrics.macroDropLineWidth, 0))
    }

    private func plateY(_ y: CGFloat, contentHeight: CGFloat) -> CGFloat {
        let centered = y - Metrics.macroDragPlateHeight / 2
        return min(max(centered, 0),
                   max(contentHeight - Metrics.macroDragPlateHeight, 0))
    }

    private func insert(_ steps: [MacroStep]) {
        coordinator.insertMacroSteps(steps)
    }

    private func recordKeystroke() {
        guard coordinator.macroDraft != nil else { return }
        guard !recorder.isRecording else {
            recorder.cancel()
            return
        }
        macroRecorder.cancel()
        let coordinator = self.coordinator
        coordinator.beginRecordingPause()
        recorder.start(
            capture: { code, modifiers in
                coordinator.insertMacroSteps(
                    MacroEditing.pressSteps(code: code, modifiers: modifiers))
            },
            finish: { coordinator.endRecordingPause() }
        )
    }

    private func save() {
        guard nameError == nil else { return }
        if !coordinator.saveMacroDraft() {
            reportFailure()
        }
    }

    private func reportFailure() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Could not save the macro")
        alert.informativeText = coordinator.store.lastError
            ?? String(localized: "The write did not complete, so the changes remain unsaved.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }

    private var separator: some View {
        Rectangle().fill(Theme.controlOutline).frame(height: 1)
    }

    private var columnSeparator: some View {
        Rectangle()
            .fill(Theme.separator)
            .frame(width: 1)
            .frame(maxHeight: .infinity)
    }
}

private struct MacroCheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        MacroCheckboxBody(configuration: configuration)
    }

    private struct MacroCheckboxBody: View {
        let configuration: ToggleStyleConfiguration
        @Environment(\.ink) private var ink
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Button {
                configuration.isOn.toggle()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: Metrics.macroStepCheckboxRadius)
                        .fill(configuration.isOn
                              ? Theme.macroCheckboxCheckedBase
                              : Theme.macroCheckboxBackground)
                    if configuration.isOn {
                        RoundedRectangle(cornerRadius: Metrics.macroStepCheckboxRadius)
                            .fill(ink.opacity(Metrics.macroStepCheckboxInkTint))
                        Image(systemName: "checkmark")
                            .font(.system(size: Metrics.macroStepCheckboxCheckSize,
                                          weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: Metrics.macroStepCheckboxSize,
                       height: Metrics.macroStepCheckboxSize)
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.macroStepCheckboxRadius)
                        .strokeBorder(configuration.isOn
                                      ? ink
                                      : Theme.macroCheckboxOutline,
                                      lineWidth: Metrics.macroStepCheckboxOutlineWidth)
                )
                .opacity(isEnabled ? 1 : Theme.controlDisabledOpacity)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
                    .disabled(!isEnabled)
            }
        }
    }
}

private struct MacroStepActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        MacroStepActionBody(configuration: configuration)
    }

    private struct MacroStepActionBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .font(.system(size: Metrics.macroStepValueFontSize))
                .foregroundStyle(foreground)
                .frame(width: Metrics.macroStepActionWidth,
                       height: Metrics.macroStepActionHeight)
                .background(
                    RoundedRectangle(cornerRadius: Metrics.macroStepActionRadius)
                        .fill(isEnabled && isHovering
                              ? Theme.macroStepButtonHover : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: Metrics.macroStepActionRadius))
                .opacity(configuration.isPressed ? Metrics.buttonPressedOpacity : 1)
                .onHover { isHovering = $0 }
        }

        private var foreground: Color {
            guard isEnabled else { return Theme.disabledText }
            return isHovering ? .white : Theme.secondaryText
        }
    }
}
