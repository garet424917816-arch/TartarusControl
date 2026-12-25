import AppKit
import SwiftUI

struct MainView: View {
    @ObservedObject var coordinator: WindowModel

    @ObservedObject var windowVisibility: WindowVisibility

    @StateObject private var selection = ProfileSelection()

    @StateObject private var keys = KeySelection()

    @State private var tab: Tab = .customize

    enum Tab: String, CaseIterable, Identifiable {
        case customize, lighting, macros

        var id: Self { self }

        var title: String {
            switch self {
            case .customize: return "CUSTOMIZE"
            case .lighting: return "LIGHTING"
            case .macros: return "MACROS"
            }
        }
    }

    var body: some View {
        let accent = accentColor
        let ink = inkColor
        VStack(spacing: 0) {
            profileBar(accent: accent, ink: ink)
            tabBar
            separatorHorizontal
            content(accent: accent, ink: ink)
                .environment(\.profileNames, profileNames)
                .environment(\.macroNames, macroNames)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
        }
        .background(Theme.windowBackground)
        .background(escapeCatcher)
        .foregroundStyle(Theme.primaryText)
        .contentShape(Rectangle())
        .onTapGesture { selection.requestCommit() }
        .onAppear { coordinator.refreshPermissions() }
        .onChange(of: keys.selected) { _, newValue in
            guard let draft = coordinator.draft else { return }
            let samePair = draft.profileId == coordinator.resolvedProfile?.id
                && draft.keyName == newValue
                && draft.layer == coordinator.editingLayer
            guard !samePair else { return }
            windowPerformOnMainRunLoop { coordinator.askAboutPendingDraft() }
        }
        .onChange(of: coordinator.editingLayer) { _, newLayer in
            guard let draft = coordinator.draft else { return }
            let samePair = draft.profileId == coordinator.resolvedProfile?.id
                && draft.keyName == keys.selected
                && draft.layer == newLayer
            guard !samePair else { return }
            windowPerformOnMainRunLoop { coordinator.askAboutPendingDraft() }
        }
    }

    private var tabBar: some View {
        ZStack {
            HStack(spacing: Metrics.tabSpacing) {
                ForEach(Tab.allCases) { item in
                    tabButton(item)
                }
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 16) {
                Spacer(minLength: 0)
                statusBlock
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.panelBackground)
    }

    private func tabButton(_ item: Tab) -> some View {
        let isActive = tab == item
        return Button { selectTab(item) } label: {
            Text(item.title)
                .font(.system(size: Metrics.tabFontSize, weight: .semibold))
                .kerning(Metrics.tabKerning)
                .foregroundStyle(isActive ? Color.white : Theme.secondaryText)
                .padding(.horizontal, Metrics.tabPaddingH)
                .frame(height: Metrics.tabHeight)
                .background(
                    RoundedRectangle(cornerRadius: Theme.rowRadius)
                        .fill(isActive ? Theme.fieldBackground : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: Theme.transition), value: isActive)
    }

    private func selectTab(_ newTab: Tab) {
        guard newTab != tab else { return }
        if tab == .macros, !coordinator.confirmMacroChange() { return }
        tab = newTab
    }

    private func openMacros(_ id: UUID?) {
        guard coordinator.confirmMacroChange() else { return }
        if let id {
            coordinator.openMacro(id: id)
        } else {
            coordinator.beginNewMacroEditor()
        }
        tab = .macros
    }

    @ViewBuilder
    private func content(accent: Color, ink: Color) -> some View {
        switch tab {
        case .customize:
            GeometryReader { geometry in
                let narrow = geometry.size.width < Metrics.customizeFullWidth
                ZStack {
                    backLayer(accent: accent, ink: ink,
                              narrow: narrow, containerWidth: geometry.size.width)
                        .padding(.top, Metrics.backLayerTopInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    frontLayer(accent: accent, ink: ink)
                }
            }
        case .lighting:
            LightingView(coordinator: coordinator, windowVisibility: windowVisibility)
        case .macros:
            MacroTabView(coordinator: coordinator, accent: accent, ink: ink)
        }
    }

    @ViewBuilder
    private func backLayer(accent: Color, ink: Color,
                           narrow: Bool, containerWidth: CGFloat) -> some View {
        if let map = coordinator.deviceMap {
            let deviceWidth = map.layout.width * Metrics.layoutScale
            let pairWidth = deviceWidth
                + Metrics.backLayerGap * Metrics.layoutScale
                + Metrics.sidePanelWidth * Metrics.layoutScale
            let rightEmpty = map.layout.width
                - (map.layout.deviceBox.x + map.layout.deviceBox.width)
            let visibleShift = narrow
                ? (map.layout.deviceBox.x - rightEmpty) * Metrics.layoutScale / 2
                : map.layout.deviceBox.x * Metrics.layoutScale / 2
            let contentWidth = narrow ? deviceWidth : pairWidth
            let baseLeft = (containerWidth - contentWidth) / 2
            let maxLeft = max(Metrics.keyListWidth,
                              containerWidth - Metrics.editorWidth - contentWidth)
            let gap = containerWidth - Metrics.keyListWidth - Metrics.editorWidth
            let narrowLeft = Metrics.keyListWidth + (gap - contentWidth) / 2
            let wideLeft = min(max(baseLeft, Metrics.keyListWidth), maxLeft)
            let targetLeft = narrow
                ? min(max(narrowLeft, Metrics.keyListWidth), maxLeft)
                : wideLeft
            let offsetX = targetLeft - baseLeft
            let hintWidth = narrow ? deviceWidth : pairWidth
            VStack(alignment: .center, spacing: Metrics.layerHintSpacing) {
                layerSwitch(ink: ink)
                    .offset(x: visibleShift)
                Text(String(localized: "No key turns this layer on yet. Give a key the Hypershift type in the Normal layer."))
                    .font(.system(size: Metrics.layerHintFontSize))
                    .foregroundStyle(Theme.mutedText)
                    .multilineTextAlignment(.center)
                    .lineLimit(Metrics.layerHintLineLimit)
                    .frame(width: hintWidth, height: Metrics.layerHintHeight)
                    .offset(x: visibleShift)
                    .opacity(showsLayerHint ? 1 : 0)
                    .accessibilityHidden(!showsLayerHint)

                HStack(alignment: .top, spacing: Metrics.backLayerGap * Metrics.layoutScale) {
                    DeviceLayoutView(map: map,
                                     bindings: bindings,
                                     accent: accent,
                                     ink: ink,
                                     selection: keys,
                                     ownLayerKeys: ownLayerKeys)
                    if !narrow {
                        SidePanelView(map: map,
                                      bindings: bindings,
                                      accent: accent,
                                      ink: ink,
                                      selection: keys,
                                      profileNames: profileNames,
                                      macroNames: macroNames,
                                      ownLayerKeys: ownLayerKeys)
                            .padding(.top, map.layout.deviceBox.y * Metrics.layoutScale)
                    }
                }
            }
            .fixedSize()
            .offset(x: offsetX)
        } else {
            mapMissing.frame(maxWidth: 420)
        }
    }

    private func layerSwitch(ink: Color) -> some View {
        HStack(spacing: Metrics.layerSpacing) {
            ForEach(BindingLayer.allCases, id: \.self) { layer in
                layerButton(layer, ink: ink)
            }
        }
    }

    private func layerButton(_ layer: BindingLayer, ink: Color) -> some View {
        let isActive = coordinator.editingLayer == layer
        return Button { coordinator.editingLayer = layer } label: {
            Text(layerTitle(layer))
                .font(.system(size: Metrics.buttonFontSize, weight: .medium))
                .foregroundStyle(isActive ? Theme.rowSelected : Theme.primaryText)
                .padding(.horizontal, Metrics.layerPaddingH)
                .frame(height: Metrics.layerHeight)
                .background(
                    RoundedRectangle(cornerRadius: Theme.rowRadius)
                        .fill(isActive ? ink : Theme.fieldBackground)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: Theme.transition), value: isActive)
    }

    private func layerTitle(_ layer: BindingLayer) -> String {
        switch layer {
        case .normal: return String(localized: "Normal")
        case .hypershift: return String(localized: "Hypershift")
        }
    }

    private var showsLayerHint: Bool {
        coordinator.editingLayer == .hypershift
            && (coordinator.resolvedProfile?.hypershiftHoldKeys.isEmpty ?? true)
    }

    private func frontLayer(accent: Color, ink: Color) -> some View {
        HStack(spacing: 0) {
            keyListColumn(ink: ink)
                .frame(width: Metrics.keyListWidth)
                .background(Theme.menuBackground)
                .overlay(alignment: .trailing) { separator }

            Spacer(minLength: 0)

            editorColumn(accent: accent, ink: ink)
                .frame(width: Metrics.editorWidth)
                .background(Theme.menuBackground)
                .overlay(alignment: .leading) { separator }
        }
    }

    private var bindings: [String: Action] {
        guard let profile = coordinator.resolvedProfile else { return [:] }
        guard coordinator.editingLayer == .hypershift else { return profile.keyBindings }
        var result = profile.effectiveBindings(in: .hypershift)
        for name in profile.hypershiftHoldKeys {
            result[name] = profile.keyBindings[name]
        }
        return result
    }

    private var ownLayerKeys: Set<String>? {
        guard coordinator.editingLayer == .hypershift else { return nil }
        guard let profile = coordinator.resolvedProfile else { return [] }
        return Set(profile.hypershiftLayer.keys)
            .subtracting(profile.hypershiftHoldKeys)
    }

    private var profileNames: [UUID: String] {
        Dictionary(coordinator.store.profiles.map { ($0.id, $0.name) },
                   uniquingKeysWith: { first, _ in first })
    }

    private var macroNames: [UUID: String] {
        Dictionary(coordinator.store.macros.map { ($0.id, $0.name) },
                   uniquingKeysWith: { first, _ in first })
    }

    private var separator: some View {
        Rectangle()
            .fill(Theme.separator)
            .frame(width: 1)
            .frame(maxHeight: .infinity)
    }

    private func profileBar(accent: Color, ink: Color) -> some View {
        ProfileBar(coordinator: coordinator, selection: selection,
                   accent: accent, ink: ink)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Theme.panelBackground)
    }

    private var statusBlock: some View {
        HStack(spacing: Metrics.statusSpacing) {
            if !coordinator.permissionsAllGranted {
                Label(String(localized: "Permissions missing"), systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: Metrics.statusFontSize))
                    .foregroundStyle(Theme.warning)
            }

            VStack(alignment: .trailing, spacing: Metrics.statusLineSpacing) {
                HStack(spacing: Metrics.statusDotSpacing) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: Metrics.statusDotSize,
                               height: Metrics.statusDotSize)
                    Text(engineLabel)
                        .font(.system(size: Metrics.statusFontSize))
                        .foregroundStyle(Theme.primaryText)
                }
                deviceLine
            }

            Button(coordinator.state.isRunning ? String(localized: "Pause") : String(localized: "Start")) {
                coordinator.toggle()
            }
            .buttonStyle(PanelButtonStyle())
            .disabled(!coordinator.permissionsAllGranted)
        }
        .fixedSize()
    }

    @ViewBuilder
    private var deviceLine: some View {
        if coordinator.deviceState == .present {
            if let device = coordinator.deviceName {
                Text(device)
                    .font(.system(size: Metrics.statusDeviceFontSize))
                    .foregroundStyle(Theme.mutedText)
            }
        } else {
            HStack(spacing: 5) {
                if let device = coordinator.deviceName {
                    Text(device)
                        .font(.system(size: Metrics.statusDeviceFontSize))
                        .foregroundStyle(Theme.mutedText)
                }
                Text(coordinator.deviceState.label)
                    .font(.system(size: Metrics.statusDeviceFontSize))
                    .foregroundStyle(Theme.warning)
            }
        }
    }

    private var statusDotColor: Color {
        coordinator.state.isRunning && coordinator.deviceState == .present
            ? Theme.ok : Theme.warning
    }

    private var engineLabel: String {
        switch coordinator.state {
        case .running: return String(localized: "Remapping active")
        case .idle: return String(localized: "Remapping paused")
        case .failed(let reason): return reason
        }
    }

    @ViewBuilder
    private func keyListColumn(ink: Color) -> some View {
        if let map = coordinator.deviceMap {
            KeyListView(map: map,
                        bindings: bindings,
                        ink: ink,
                        selection: keys,
                        profileNames: profileNames,
                        macroNames: macroNames,
                        ownLayerKeys: ownLayerKeys)
        } else {
            mapMissing
        }
    }

    private var mapMissing: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(String(localized: "Device map could not be read"), systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.orange)
            Text(coordinator.mapError ?? String(localized: "Unknown reason."))
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
    }

    private var accentRGB: RGB {
        Theme.accentRGB(for: coordinator.resolvedProfile?.lighting)
    }

    private var accentColor: Color {
        Color(accentRGB)
    }

    private var inkColor: Color {
        Color(ReadableAccent.ink(accentRGB, on: Theme.chrome))
    }

    @ViewBuilder
    private func editorColumn(accent: Color, ink: Color) -> some View {
        if let map = coordinator.deviceMap {
            BindingEditorView(map: map,
                              bindings: bindings,
                              accent: accent,
                              ink: ink,
                              selection: keys,
                              coordinator: coordinator,
                              profileNames: profileNames,
                              macroNames: macroNames,
                              openMacros: openMacros)
        } else {
            mapMissing
        }
    }

    private var separatorHorizontal: some View {
        Rectangle()
            .fill(Theme.separator)
            .frame(height: 1)
    }

    @ViewBuilder
    private var escapeCatcher: some View {
        if tab == .customize {
            EscapeCatcher { keys.clear() }
        }
    }
}

struct EscapeCatcher: View {
    let action: () -> Void

    var body: some View {
        Button("") { action() }
            .keyboardShortcut(.escape, modifiers: [])
            .opacity(0)
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
