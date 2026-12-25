import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

struct ProfileBar: View {
    @ObservedObject var coordinator: WindowModel
    @ObservedObject var selection: ProfileSelection
    let accent: Color
    let ink: Color

    @State private var isRenaming = false
    @State private var nameDraft = ""
    @State private var nameDraftProfileId: UUID?

    @State private var nameSelection: TextSelection?
    @FocusState private var nameFocused: Bool

    @State private var windowTitleDraftProfileId: UUID?
    @State private var windowTitleDraft = ""
    @State private var windowTitleSelection: TextSelection?
    @FocusState private var windowTitleFocused: Bool

    @State private var createdProfile: CreatedProfile?

    private struct CreatedProfile {
        let id: UUID
        let previousId: UUID?
    }

    @State private var confirmingDelete = false
    @State private var confirmingReset = false

    @State private var runningApps: [RunningApp] = []

    @State private var boundWindowTitles: [String] = []

    private static let controlWidth: CGFloat = 200

    private static let controlGap: CGFloat = 8

    @State private var candidate: AppCandidate?

    private struct AppCandidate {
        let name: String
        let url: URL
    }

    private static let menuIconSize: CGFloat = 16

    private var selected: Profile? {
        coordinator.store.profiles.first { $0.id == selection.selectedId }
    }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                HStack(spacing: 8) {
                    Text(String(localized: "Profile"))
                        .font(.system(size: Metrics.barLabelFontSize, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)

                    if isRenaming {
                        nameField
                    } else {
                        picker
                    }
                    menu

                    Text(String(localized: "App"))
                        .font(.system(size: Metrics.barLabelFontSize, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.leading, 16)

                    if windowTitleDraftProfileId != nil {
                        windowTitleField
                    } else {
                        appBinding
                    }

                    saveButton
                        .padding(.leading, 16)
                }

                HStack(spacing: 12) {
                    Spacer(minLength: 0)
                    autoswitchToggle
                }
            }
            subtitle
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            selectIfNeeded()
            coordinator.setWindowSelection(selection.selectedId)
            coordinator.profileSwitchHandler = handleProfileSwitchRequest
            refreshRunningApps()
            coordinator.commitFieldDrafts = commitFieldDrafts
        }
        .onChange(of: coordinator.store.profiles.count) { _, _ in selectIfNeeded() }
        .onChange(of: selection.renameRequests) { _, _ in beginRename() }
        .onChange(of: selection.commitRequests) { _, _ in
            commitFieldDrafts()
        }
        .onChange(of: selection.selectedId) { _, id in
            cancelWindowTitleEdit()
            candidate = nil
            coordinator.setWindowSelection(id)
            refreshRunningApps()
        }
        .onReceive(NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            refreshRunningApps()
        }
        .onReceive(NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            refreshRunningApps()
        }
        .onReceive(NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
                refreshBoundWindowTitles()
            }
        }
        .confirmationDialog("Delete profile “\(selected?.name ?? "")”?",
                            isPresented: $confirmingDelete) {
            Button(String(localized: "Delete"), role: .destructive) { delete() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Profile bindings will be lost and cannot be recovered. Unsaved changes to this profile will also be lost."))
        }
        .confirmationDialog("Reset “\(selected?.name ?? "")” to factory layout?",
                            isPresented: $confirmingReset) {
            Button(String(localized: "Restore Defaults"), role: .destructive) { reset() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "All bindings in this profile will be replaced with the factory key symbols."))
        }
    }

    private func selectIfNeeded() {
        guard selected == nil else { return }
        selection.selectedId = coordinator.resolvedProfile?.id
            ?? coordinator.store.profiles.first?.id
    }

    private func handleProfileSwitchRequest(_ id: UUID) {
        windowPerformOnMainRunLoop {
            guard id != selection.selectedId else { return }
            guard coordinator.store.profiles.contains(where: { $0.id == id }) else { return }
            guard !coordinator.isAskingAboutDraft else { return }
            commitFieldDrafts()
            guard coordinator.confirmProfileChange() else { return }
            selection.selectedId = id
            coordinator.selectProfile(id: id)
        }
    }

    private var picker: some View {
        DropdownField(height: Metrics.barFieldHeight) {
            if let profile = selected {
                profileLabel(profile, icon: coordinator.store.unsavedProfileIds.contains(profile.id))
            } else {
                Text("")
            }
        } content: {
            ForEach(coordinator.store.profiles) { profile in
                MenuChoice(isSelected: selection.selectedId == profile.id,
                           action: { chooseProfile(profile.id) }) {
                    profileLabel(profile,
                                 icon: coordinator.store.unsavedProfileIds.contains(profile.id))
                }
            }
        }
        .frame(width: Self.controlWidth)
    }

    @ViewBuilder
    private func profileLabel(_ profile: Profile, icon: Bool) -> some View {
        if icon {
            Label(profile.name, systemImage: "pencil")
        } else {
            Text(profile.name)
        }
    }

    private func chooseProfile(_ id: UUID) {
        guard id != selection.selectedId else { return }
        windowPerformOnMainRunLoop {
            guard coordinator.confirmProfileChange() else {
                selection.objectWillChange.send()
                return
            }
            selection.selectedId = id
            coordinator.selectProfile(id: id)
        }
    }

    private var autoswitchToggle: some View {
        Toggle(String(localized: "Auto-switch"), isOn: $coordinator.autoSwitchEnabled)
            .toggleStyle(AutoSwitchToggleStyle(ink: ink, accent: accent))
    }

    private var trimmedName: String {
        nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var draftedWindowTitlePrefix: String? {
        let trimmed = windowTitleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var hasFieldChanges: Bool {
        if isRenaming, let id = nameDraftProfileId,
           let profile = coordinator.store.profiles.first(where: { $0.id == id }),
           !trimmedName.isEmpty, trimmedName != profile.name { return true }

        guard let id = windowTitleDraftProfileId,
              let profile = coordinator.store.profiles.first(where: { $0.id == id }) else { return false }
        return draftedWindowTitlePrefix != profile.windowTitlePrefix
    }

    private var saveButton: some View {
        let canSave = !coordinator.store.isReadOnly && (coordinator.hasUnsavedWork || hasFieldChanges)
        return Button { coordinator.saveEditingProfile() } label: {
            Text(String(localized: "Save Profile"))
        }
        .buttonStyle(PanelButtonStyle(height: Metrics.saveButtonHeight,
                                      paddingH: Metrics.saveButtonPaddingH,
                                      weight: .medium))
        .disabled(!canSave)
        .help(coordinator.store.isReadOnly
              ? String(localized: "Saving is blocked: the profiles file could not be read at launch")
              : String(localized: "Save unsaved changes to this window’s profile"))
    }

    private var nameField: some View {
        TextField("", text: $nameDraft, selection: $nameSelection)
            .textFieldStyle(.roundedBorder)
            .focused($nameFocused)
            .onSubmit { commitRename() }
            .onExitCommand { exitCommand() }
            .frame(width: Self.controlWidth)
    }

    private var windowTitleField: some View {
        TextField("", text: $windowTitleDraft, selection: $windowTitleSelection)
            .textFieldStyle(.roundedBorder)
            .focused($windowTitleFocused)
            .onSubmit { commitWindowTitle() }
            .onExitCommand { cancelWindowTitleEdit() }
            .frame(width: Self.controlWidth)
    }

    private var appBinding: some View {
        HStack(spacing: Self.controlGap) {
            appMenu
            Button(String(localized: "Bind")) {
                guard let candidate else { return }
                bind(to: candidate.url)
                self.candidate = nil
            }
            .buttonStyle(PanelButtonStyle())
            .disabled(bindingControlsDisabled || !canBindCandidate)
        }
    }

    private var canBindCandidate: Bool {
        guard let candidate else { return false }
        return candidate.url.path != selected?.appBundlePath
    }

    private var appMenu: some View {
        DropdownField(height: Metrics.barFieldHeight) {
            HStack(spacing: 6) {
                if let candidate {
                    Image(nsImage: menuIcon(NSWorkspace.shared.icon(forFile: candidate.url.path)))
                    Text(candidate.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    if let icon = boundIcon {
                        Image(nsImage: menuIcon(icon))
                    }
                    Text(boundTitle ?? String(localized: "Not bound"))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        } content: {
            if let title = boundTitle {
                MenuChoice(isSelected: candidate == nil,
                           action: { candidate = nil }) {
                    Label {
                        Text(title)
                    } icon: {
                        if let icon = boundIcon {
                            Image(nsImage: menuIcon(icon))
                        }
                    }
                }
                .disabled(candidate == nil)
            } else {
                MenuChoice(String(localized: "Not Bound"),
                           isSelected: candidate == nil,
                           action: { candidate = nil })
                    .disabled(candidate == nil)
            }

            if !runningApps.isEmpty {
                Divider()

                ForEach(runningApps) { app in
                    MenuChoice(isSelected: isCandidate(app.bundleURL),
                               action: {
                        candidate = AppCandidate(name: app.name, url: app.bundleURL)
                    }) {
                        Label {
                            Text(app.name)
                        } icon: {
                            Image(nsImage: menuIcon(NSWorkspace.shared.icon(forFile: app.path)))
                        }
                    }
                }
            }

            if selected?.isAppBound == true {
                Divider()
                windowMenuItems
            }

            Divider()

            Button(String(localized: "Choose Another…")) { chooseCandidateByPanel() }
            Button(String(localized: "Remove Binding")) { unbind() }
                .disabled(selected?.isAppBound != true)
        }
        .frame(width: Self.controlWidth)
        .disabled(bindingControlsDisabled)
    }

    private func isCandidate(_ url: URL) -> Bool {
        guard let candidate else { return false }
        return candidate.url.standardizedFileURL.path == url.standardizedFileURL.path
    }

    private var bindingControlsDisabled: Bool {
        selected == nil || coordinator.store.isReadOnly
    }

    private var boundTitle: String? {
        let application: String?
        if let path = selected?.appBundlePath {
            application = FileManager.default.displayName(atPath: path)
        } else {
            application = selected?.appBinding
        }
        guard let application else { return nil }
        guard let prefix = selected?.windowTitleRule else { return application }
        return "\(application) · \(prefix)"
    }

    @ViewBuilder
    private var windowMenuItems: some View {
        let titles = boundWindowTitles
        if titles.isEmpty {
            Button(String(localized: "Window…")) { beginWindowTitleEdit("") }
        } else {
            Menu {
                ForEach(titles, id: \.self) { title in
                    Button(title) { beginWindowTitleEdit(title) }
                }
                Divider()
                Button(String(localized: "Enter Title…")) { beginWindowTitleEdit("") }
            } label: {
                Text(String(localized: "Window…"))
            }
        }

        if selected?.windowTitleRule != nil {
            Button(String(localized: "Remove Window Binding")) {
                clearWindowTitleBinding()
            }
        }
    }

    private var boundApplication: NSRunningApplication? {
        guard let profile = selected else { return nil }
        if let path = profile.appBundlePath {
            return NSWorkspace.shared.runningApplications.first {
                $0.bundleURL?.standardizedFileURL.path == path
            }
        }
        guard let identifier = profile.appBinding else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first
    }

    private func refreshBoundWindowTitles() {
        guard let app = boundApplication else {
            boundWindowTitles = []
            return
        }
        boundWindowTitles = WindowTitleWatcher.windowTitles(of: app.processIdentifier)
    }

    private func refreshRunningApps() {
        let boundPath = selected?.appBundlePath
        var seen = Set<String>()

        runningApps = NSWorkspace.shared.runningApplications
            .filter { AppActivationWatcher.isSignificant($0) }
            .compactMap { app -> RunningApp? in
                guard let url = app.bundleURL?.standardizedFileURL else { return nil }
                let path = url.path
                guard seen.insert(path).inserted else { return nil }
                guard path != boundPath else { return nil }
                return RunningApp(path: path,
                                  name: app.localizedName
                                      ?? url.deletingPathExtension().lastPathComponent,
                                  bundleURL: url)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        refreshBoundWindowTitles()
    }

    private var menu: some View {
        let readOnly = coordinator.store.isReadOnly
        return Menu {
            Button(String(localized: "Add")) { add() }
                .disabled(readOnly)
            Button(String(localized: "Duplicate")) { duplicate() }
                .disabled(selected == nil || readOnly)
            Button(String(localized: "Rename")) { selection.requestRename() }
                .disabled(selected == nil || readOnly)

            Divider()

            Button(String(localized: "Make Default")) { makeDefault() }
                .disabled(selected == nil || readOnly || (selected?.isDefault ?? true))

            Divider()

            Button(String(localized: "Import…")) { importProfiles() }
                .disabled(readOnly)
            Button(String(localized: "Export…")) { exportProfile() }
                .disabled(selected == nil)

            Divider()

            Button(String(localized: "Restore Defaults")) { confirmingReset = true }
                .disabled(selected == nil || readOnly)
            Button(String(localized: "Delete"), role: .destructive) { confirmingDelete = true }
                .disabled(selected == nil || readOnly || coordinator.store.profiles.count < 2)
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: Metrics.menuButtonWidth, height: Metrics.buttonHeight)
        }
        .menuStyle(.button)
        .buttonStyle(PanelButtonStyle(height: Metrics.buttonHeight, paddingH: 0,
                                      dimsWhenPressed: false))
        .menuIndicator(.hidden)
    }

    private var subtitle: some View {
        subtitleText
            .font(.system(size: Metrics.barSubtitleFontSize))
            .lineLimit(1)
    }

    private var subtitleText: Text {
        let base: Color = missingBundle ? .orange : Theme.mutedText
        guard let profile = selected else {
            return Text(String(localized: "No profile")).foregroundStyle(base)
        }

        var parts: [Text] = []
        if missingBundle {
            parts.append(Text(String(localized: "app not found at its saved path"))
                .foregroundStyle(base))
        }

        if profile.isDefault {
            parts.append(Text(String(localized: "default")).foregroundStyle(base))
        }
        if coordinator.store.hasUnsavedChanges(id: profile.id) {
            parts.append(Text(String(localized: "has unsaved changes"))
                .foregroundStyle(Theme.primaryText))
        }
        parts.append(Text(actingText).foregroundStyle(base))

        var result = parts[0]
        for part in parts.dropFirst() {
            result = result + Text(" · ").foregroundStyle(base) + part
        }
        return result
    }

    private var actingText: String {
        guard let acting = coordinator.resolvedProfile else { return String(localized: "nothing is active") }
        let source: String
        if coordinator.editingProfileId != nil {
            source = String(localized: "window profile")
        } else if coordinator.isAutoSwitched {
            source = String(localized: "per app \(coordinator.watcher.localizedName ?? "?")")
        } else {
            source = coordinator.autoSwitchEnabled ? String(localized: "manual choice") : String(localized: "auto-switch is off")
        }

        guard acting.id != selection.selectedId else { return String(localized: "active, \(source)") }
        return String(localized: "another profile is active: “\(acting.name)”, \(source)")
    }

    private var missingBundle: Bool {
        guard let path = selected?.appBundlePath else { return false }
        return !FileManager.default.fileExists(atPath: path)
    }

    private var boundIcon: NSImage? {
        guard let path = selected?.appBundlePath,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return NSWorkspace.shared.icon(forFile: path)
    }

    private func menuIcon(_ image: NSImage) -> NSImage {
        let copy = image.copy() as! NSImage
        copy.size = NSSize(width: Self.menuIconSize, height: Self.menuIconSize)
        return copy
    }

    private func beginRename(selectingAll: Bool = false, creation: CreatedProfile? = nil) {
        commitWindowTitle()
        nameDraftProfileId = selected?.id
        nameDraft = selected?.name ?? ""
        if selectingAll, !nameDraft.isEmpty {
            nameSelection = TextSelection(range: nameDraft.startIndex..<nameDraft.endIndex)
        } else {
            nameSelection = nil
        }
        createdProfile = creation
        isRenaming = true
        nameFocused = true
    }

    private func commitFieldDrafts() {
        commitRename()
        commitWindowTitle()
    }

    private func commitRename() {
        guard isRenaming else { return }
        isRenaming = false
        nameFocused = false
        nameSelection = nil
        createdProfile = nil

        guard let id = nameDraftProfileId else { return }
        nameDraftProfileId = nil
        guard var profile = coordinator.store.profiles.first(where: { $0.id == id }) else {
            return
        }
        let name = trimmedName
        guard !name.isEmpty, name != profile.name else { return }
        profile.name = name
        coordinator.updateProfile(profile)
    }

    private func exitCommand() {
        guard let created = createdProfile else {
            commitRename()
            return
        }
        cancelCreation(created)
    }

    private func beginWindowTitleEdit(_ initial: String) {
        guard let profile = selected, profile.isAppBound else { return }
        commitRename()
        windowTitleDraft = initial
        windowTitleSelection = initial.isEmpty
            ? nil
            : TextSelection(range: initial.endIndex..<initial.endIndex)
        windowTitleDraftProfileId = profile.id
        windowTitleFocused = true
    }

    private func commitWindowTitle() {
        guard let id = windowTitleDraftProfileId else { return }
        windowTitleDraftProfileId = nil
        windowTitleFocused = false
        windowTitleSelection = nil

        guard var profile = coordinator.store.profiles.first(where: { $0.id == id }) else { return }
        let next = draftedWindowTitlePrefix
        guard next != profile.windowTitlePrefix else { return }
        profile.windowTitlePrefix = next
        coordinator.updateProfile(profile)
    }

    private func cancelWindowTitleEdit() {
        guard windowTitleDraftProfileId != nil else { return }
        windowTitleDraftProfileId = nil
        windowTitleFocused = false
        windowTitleSelection = nil
        windowTitleDraft = ""
    }

    private func clearWindowTitleBinding() {
        guard var profile = selected, profile.windowTitlePrefix != nil else { return }
        profile.windowTitlePrefix = nil
        coordinator.updateProfile(profile)
    }

    private func cancelCreation(_ created: CreatedProfile) {
        isRenaming = false
        nameFocused = false
        nameSelection = nil
        createdProfile = nil
        nameDraftProfileId = nil

        coordinator.revertProfile(id: created.id)

        guard let previousId = created.previousId,
              coordinator.store.profiles.contains(where: { $0.id == previousId }) else {
            selection.selectedId = coordinator.resolvedProfile?.id
                ?? coordinator.store.profiles.first?.id
            return
        }

        selection.selectedId = previousId
        coordinator.selectProfile(id: previousId)
    }

    private func add() {
        guard coordinator.confirmProfileChange() else { return }

        let previousId = selection.selectedId
        let profile = Profile(name: coordinator.store.uniqueName(base: String(localized: "New Profile")),
                              keyBindings: coordinator.factoryBindings())
        coordinator.store.addProfile(profile)
        open(profile)
        beginRename(selectingAll: true,
                    creation: CreatedProfile(id: profile.id, previousId: previousId))
    }

    private func duplicate() {
        guard let id = selection.selectedId else { return }
        guard coordinator.confirmProfileChange() else { return }

        guard let copy = coordinator.duplicateProfile(id: id) else { return }
        open(copy)
        beginRename(selectingAll: true,
                    creation: CreatedProfile(id: copy.id, previousId: id))
    }

    private func open(_ profile: Profile) {
        selection.selectedId = profile.id
        coordinator.selectProfile(id: profile.id)
    }

    private func delete() {
        guard let id = selection.selectedId else { return }
        coordinator.removeProfile(id: id)
        selection.selectedId = coordinator.resolvedProfile?.id
            ?? coordinator.store.profiles.first?.id
    }

    private func reset() {
        guard let id = selection.selectedId else { return }
        coordinator.resetProfileBindings(id: id)
    }

    private func makeDefault() {
        guard let id = selection.selectedId else { return }
        coordinator.setDefaultProfile(id: id)
    }

    private func unbind() {
        guard var profile = selected else { return }
        profile.appBinding = nil
        profile.appBundlePath = nil
        coordinator.updateProfile(profile)
        refreshRunningApps()
    }

    private func bind(to url: URL) {
        guard var profile = selected else { return }
        let previous = profile
        profile.appBinding = Bundle(url: url)?.bundleIdentifier
        profile.appBundlePath = url.standardizedFileURL.path
        if Profile.rebindingClearsWindowTitle(from: previous, to: profile) {
            profile.windowTitlePrefix = nil
        }

        let holders = ProfileStore.profilesHoldingBinding(of: profile,
                                                          among: coordinator.store.profiles,
                                                          excluding: profile.id)
        if !holders.isEmpty {
            guard confirmBindingTransfer(from: holders.map(\.name), to: profile.name) else { return }
            for holder in holders {
                coordinator.updateProfile(holder.releasingAppBinding())
            }
        }

        coordinator.updateProfile(profile)
        refreshRunningApps()
    }

    private func confirmBindingTransfer(from sources: [String], to target: String) -> Bool {
        let list = sources.map { "«\($0)»" }.joined(separator: ", ")
        let who = sources.count == 1 ? String(localized: "the profile \(list)") : String(localized: "the profiles \(list)")
        let loses = sources.count == 1
            ? String(localized: "Profile \(list) will lose it.")
            : String(localized: "Profiles \(list) will lose it.")

        let alert = NSAlert()
        alert.messageText = String(localized: "The app is already bound to \(who).")
        alert.informativeText = String(localized: "Move the binding to “\(target)”? \(loses)")
        alert.addButton(withTitle: String(localized: "Move"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func chooseCandidateByPanel() {
        guard selected != nil else { return }

        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "Choose")

        guard panel.runModal() == .OK, let url = panel.url else { return }

        let chosen = url.standardizedFileURL
        guard chosen.path != selected?.appBundlePath else { return }
        candidate = AppCandidate(name: FileManager.default.displayName(atPath: chosen.path),
                                 url: chosen)
    }

    private func exportProfile() {
        guard let profile = selected else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = ProfileTransfer.suggestedFileName(for: profile.name)
        panel.prompt = String(localized: "Export")

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try ProfileTransfer.write([profile], to: url)
        } catch {
            report(String(localized: "Could not write the file"), error.localizedDescription)
        }
    }

    private func importProfiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = String(localized: "Import")

        guard panel.runModal() == .OK, let url = panel.url else { return }

        let read: ProfileTransfer.ReadResult
        do {
            read = try ProfileTransfer.read(from: url)
        } catch {
            report(String(localized: "The file could not be read"), error.localizedDescription)
            return
        }
        logImportedLegacyRipple(read.legacyRippleProfileNames)

        for profile in read.profiles { resolve(profile) }

        coordinator.reapplyBindings()
        coordinator.refreshLighting()
    }

    private static var windowJournalURL: URL {
        DiagnosticLog.directory.appendingPathComponent("window.log")
    }

    private func logImportedLegacyRipple(_ names: [String]) {
        guard !names.isEmpty else { return }
        for name in names {
            DiagnosticLog.write("імпорт: профіль «\(name)»: ефект ripple прочитано як "
                                + "reactive (колір збережено)", to: Self.windowJournalURL)
        }
        DiagnosticLog.flush()
    }

    private func resolve(_ profile: Profile) {
        var name = profile.name

        while coordinator.store.profile(named: name) != nil {
            guard let entered = askName(prefill: name, original: profile.name) else { return }

            if coordinator.store.profile(named: entered) == nil {
                coordinator.store.addImported(profile, named: entered)
                return
            }

            if confirmOverwrite(named: entered) {
                let replacedId = coordinator.store.profile(named: entered)?.id
                coordinator.store.overwriteImported(profile, named: entered)
                if let replacedId { coordinator.discardDraft(forProfile: replacedId) }
                return
            }

            name = entered
        }

        coordinator.store.addImported(profile, named: name)
    }

    private func askName(prefill: String, original: String) -> String? {
        let alert = NSAlert()
        alert.messageText = String(localized: "Profile “\(original)” already exists")
        alert.informativeText = String(localized: "Enter a different name. If you keep the existing one, you will be offered to overwrite that profile.")
        alert.addButton(withTitle: String(localized: "Next"))
        alert.addButton(withTitle: String(localized: "Skip"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = prefill
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }

        let entered = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return entered.isEmpty ? prefill : entered
    }

    private func confirmOverwrite(named name: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Overwrite profile “\(name)”?")
        alert.informativeText = String(localized: "Its bindings and lighting will be replaced with the imported ones. The app binding and default-profile status will be kept.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "Overwrite"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func report(_ title: String, _ details: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = details
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }
}

private struct RunningApp: Identifiable {
    let path: String
    let name: String
    let bundleURL: URL

    var id: String { path }
}
