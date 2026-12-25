import SwiftUI

struct LightingView: View {
    @ObservedObject var coordinator: WindowModel

    @ObservedObject var windowVisibility: WindowVisibility

    @StateObject private var deviceSelection = KeySelection()

    @State private var preview = LightingPreviewModel(seed: 0x5449_4D45)

    @State private var colorTarget: LightingTarget?

    @State private var blockColor = HSVColor(hue: 0, saturation: 0, value: 1)

    @State private var targetStopGradient: Gradient?

    @State private var canvasZoom: CGFloat = 1

    @State private var gridTransform: LEDGridTransform?

    @State private var pinchStartZoom: CGFloat?

    @State private var isHoveringLayout = false

    var body: some View {
        HStack(spacing: 0) {
            cardsColumn
                .frame(width: Metrics.keyListWidth)
                .frame(maxHeight: .infinity)
                .background(Theme.menuBackground)
                .overlay(alignment: .trailing) { separator }
            centerColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            rightColumn
                .frame(width: Metrics.editorWidth)
                .frame(maxHeight: .infinity)
                .background(Theme.menuBackground)
                .overlay(alignment: .leading) { separator }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.ink, inkColor)
        .environment(\.accent, accentColor)
        .onChange(of: coordinator.resolvedProfile?.id) { _, _ in resetTarget() }
        .onChange(of: coordinator.store.isReadOnly) { _, readOnly in
            if readOnly { resetTarget() }
        }
        .onChange(of: effectKind) { _, _ in resetTarget() }
        .onChange(of: coordinator.resolvedProfile?.lighting) { _, lighting in
            guard let target = colorTarget, let lighting else { return }
            if !isAvailable(target, in: lighting) { resetTarget(); return }
            if case .stop = target,
               stopGradient(of: lighting) != targetStopGradient {
                resetTarget()
            }
        }
        .onReceive(coordinator.lighting.$sentFrame) { frame in
            preview.update(sentFrame: frame)
        }
        .background(EscapeCatcher {
            deviceSelection.clear()
            resetTarget()
        })
    }

    @ViewBuilder
    private var centerColumn: some View {
        if let map = coordinator.deviceMap {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Metrics.backLayerGap) {
                    LightingLayoutView(preview: preview,
                                       map: map,
                                       bindings: coordinator.resolvedProfile?.keyBindings ?? [:],
                                       accent: accentColor,
                                       ink: inkColor,
                                       selection: deviceSelection,
                                       onPaint: targetAction,
                                       canvasZoom: effectiveCanvasZoom,
                                       gridTransform: effectiveGridTransform,
                                       centerPoint: effectCenter,
                                       onCenterChange: centerChangeAction)
                        .gesture(magnifyGesture)
                        .onHover { isHoveringLayout = $0 }
                        .overlay {
                            CanvasScrollZoomCatcher(isEnabled: isCenterEffect && isHoveringLayout) { direction in
                                zoomByWheel(direction)
                            }
                        }
                    zoomControls
                    LightingPreviewSlot(preview: preview)
                }
                .padding(.top, Metrics.lightingCardInset - map.layout.deviceBox.y * Metrics.layoutScale)
                .frame(maxWidth: .infinity)
                .onAppear {
                    if gridTransform == nil {
                        gridTransform = LEDGridTransform(map: map)
                    }
                    preview.start(lighting: coordinator.resolvedProfile?.lighting, leds: map.leds ?? [],
                                  hostVisible: windowVisibility.isVisible)
                    preview.update(sentFrame: coordinator.lighting.sentFrame)
                }
                .onDisappear {
                    preview.stop()
                }
                .onChange(of: coordinator.resolvedProfile?.lighting) { _, newValue in
                    preview.update(lighting: newValue)
                }
                .onChange(of: windowVisibility.isVisible) { _, newValue in
                    preview.setHostVisible(newValue)
                }
            }
        } else {
            Text(String(localized: "Device map not loaded."))
                .font(.callout)
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: 300, alignment: .leading)
        }
    }

    private var isCenterEffect: Bool {
        guard let effect = coordinator.resolvedProfile?.lighting.effect else { return false }
        switch effect {
        case .wheel, .tidal: return true
        case .off, .staticColor, .breathing, .spectrum, .wave, .reactive,
             .starlight, .customFrame, .fire, .wave2: return false
        }
    }

    private var effectiveGridTransform: LEDGridTransform? {
        isCenterEffect ? gridTransform : nil
    }

    private var effectiveCanvasZoom: CGFloat {
        guard isCenterEffect, let map = coordinator.deviceMap else { return 1 }
        return LightingCanvas.clamp(canvasZoom, minimum: LightingCanvas.minimumZoom(map: map))
    }

    private var effectCenter: EffectCenter? {
        guard isCenterEffect, let effect = coordinator.resolvedProfile?.lighting.effect else { return nil }
        switch effect {
        case .wheel(let settings): return settings.center
        case .tidal(let settings): return settings.center
        case .off, .staticColor, .breathing, .spectrum, .wave, .reactive,
             .starlight, .customFrame, .fire, .wave2: return nil
        }
    }

    private var centerChangeAction: ((EffectCenter) -> Void)? {
        guard isCenterEffect, !coordinator.store.isReadOnly else { return nil }
        return setCenter
    }

    private func setCenter(_ center: EffectCenter) {
        coordinator.editLighting { profile in
            switch profile.effect {
            case .wheel(let settings):
                profile.effect = .wheel(WheelSettings(speed: settings.speed,
                                                      gradient: settings.gradient,
                                                      customGradient: settings.customGradient,
                                                      counterclockwise: settings.counterclockwise,
                                                      center: center))
            case .tidal(let settings):
                profile.effect = .tidal(TidalSettings(speed: settings.speed,
                                                      colors: settings.colors,
                                                      inward: settings.inward,
                                                      center: center))
            case .off, .staticColor, .breathing, .spectrum, .wave, .reactive,
                 .starlight, .customFrame, .fire, .wave2:
                break
            }
        }
    }

    @ViewBuilder
    private var zoomControls: some View {
        if isCenterEffect, let map = coordinator.deviceMap {
            let minimum = LightingCanvas.minimumZoom(map: map)
            VStack(alignment: .leading, spacing: Metrics.lightingUnderSpacing) {
                CanvasZoomControls(
                    onZoomOut: { setZoom(canvasZoom / Metrics.canvasZoomStep, minimum: minimum) },
                    onZoomIn: { setZoom(canvasZoom * Metrics.canvasZoomStep, minimum: minimum) },
                    onFit: { setZoom(1, minimum: minimum) },
                    onResetCenter: { setCenter(.standard) },
                    canZoomOut: effectiveCanvasZoom > minimum,
                    canZoomIn: effectiveCanvasZoom < 1,
                    canResetCenter: !coordinator.store.isReadOnly)
                Label {
                    Text(String(localized: "Drag the point to change the effect"))
                        .foregroundStyle(Theme.primaryText)
                } icon: {
                    Image(systemName: "hand.point.up.left.fill")
                        .foregroundStyle(inkColor)
                }
                .font(.system(size: Metrics.lightingNoteFontSize))
            }
        }
    }

    private func setZoom(_ zoom: CGFloat, minimum: CGFloat) {
        canvasZoom = LightingCanvas.clamp(zoom, minimum: minimum)
    }

    private func zoomByWheel(_ direction: CGFloat) {
        guard isCenterEffect, let map = coordinator.deviceMap else { return }
        let minimum = LightingCanvas.minimumZoom(map: map)
        setZoom(canvasZoom * pow(Metrics.canvasZoomStep, direction), minimum: minimum)
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard isCenterEffect, let map = coordinator.deviceMap else { return }
                let minimum = LightingCanvas.minimumZoom(map: map)
                let base = pinchStartZoom ?? canvasZoom
                if pinchStartZoom == nil { pinchStartZoom = base }
                canvasZoom = LightingCanvas.clamp(base * value.magnification, minimum: minimum)
            }
            .onEnded { _ in pinchStartZoom = nil }
    }

    private var cardsColumn: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Metrics.lightingCardSpacing) {
                lightingErrorNote
                BrightnessCard(coordinator: coordinator)
                SwitchOffCard(coordinator: coordinator)
                EffectPicker(coordinator: coordinator)
                KeyReactionCard(coordinator: coordinator)
            }
            .padding(Metrics.lightingCardInset)
        }
        .defaultScrollAnchor(.top, for: .alignment)
    }

    private var rightColumn: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Metrics.lightingCardSpacing) {
                EffectSettingsView(coordinator: coordinator,
                                   selectedTarget: colorTarget,
                                   onSelectTarget: selectTarget,
                                   onStopInteraction: stopInteraction)
                painterSlot
                ColorBlockView(color: $blockColor,
                               target: colorTarget,
                               isActiveWithoutTarget: isCustomFrame,
                               hint: blockHint,
                               isReadOnly: coordinator.store.isReadOnly,
                               savedColors: coordinator.savedColors,
                               onChange: writeBlockColor,
                               onAddSaved: coordinator.addSavedColor,
                               onRemoveSaved: coordinator.removeSavedColor)
            }
            .padding(Metrics.lightingCardInset)
        }
        .defaultScrollAnchor(.top, for: .alignment)
    }

    private var blockHint: String {
        guard let lighting = coordinator.resolvedProfile?.lighting else {
            return String(localized: "No profile. Nothing to light up.")
        }
        if case .customFrame = lighting.effect {
            return String(localized: "Pick a color, then click a key or Fill All")
        }
        return hasColorTargets(lighting)
            ? String(localized: "Pick a target: a color swatch or a key")
            : String(localized: "This effect has no color")
    }

    private func hasColorTargets(_ lighting: Profile.Lighting) -> Bool {
        switch lighting.effect {
        case .customFrame, .fire, .wheel, .wave2, .staticColor, .reactive:
            return true
        case .breathing(let colors), .starlight(let colors, _):
            return colors.first != nil
        case .tidal(let settings):
            return settings.colors.first != nil
        case .off, .spectrum, .wave:
            return false
        }
    }

    @ViewBuilder
    private var separator: some View {
        Rectangle()
            .fill(Theme.border.opacity(0.5))
            .frame(width: Metrics.separatorWidth)
            .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var lightingErrorNote: some View {
        if let error = coordinator.lightingLastError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: Metrics.lightingNoteFontSize))
                .foregroundStyle(Theme.warning)
                .fixedSize(horizontal: false, vertical: true)
                .lightingCard()
        }
    }

    @ViewBuilder
    private var painterSlot: some View {
        if isCustomFrame {
            KeyPainter(coordinator: coordinator,
                       isFillAllActive: colorTarget == .allKeys,
                       onToggleFillAll: toggleFillAll)
        }
    }

    private func toggleFillAll() {
        if colorTarget == .allKeys {
            resetTarget()
        } else {
            selectTarget(.allKeys)
        }
    }

    private var isCustomFrame: Bool {
        if let effect = coordinator.resolvedProfile?.lighting.effect, case .customFrame = effect {
            return true
        }
        return false
    }

    private var targetAction: ((String, CGPoint) -> Void)? {
        if isCustomFrame, !coordinator.store.isReadOnly {
            return { name, _ in selectTarget(.key(name)) }
        }
        return nil
    }

    private var effectKind: EffectKind? {
        coordinator.resolvedProfile.map { EffectKind(current: $0.lighting.effect) }
    }

    private func selectTarget(_ target: LightingTarget) {
        if case .key = target, colorTarget == target {
            resetTarget()
            return
        }
        guard colorTarget != target else { return }
        guard !coordinator.store.isReadOnly,
              let lighting = coordinator.resolvedProfile?.lighting,
              isAvailable(target, in: lighting) else { return }

        let normalized = currentColor(of: target, in: lighting).targetNormalized
        switch target {
        case .allKeys:
            break
        case .key, .color, .stop:
            blockColor = HSVColor(normalized)
        }
        colorTarget = target
        syncLayoutSelection()
        targetStopGradient = nil
        switch target {
        case .color(let field):
            EffectSettingsView.writeColor(normalized, to: field, coordinator: coordinator)
        case .stop(let index):
            writeStopColor(normalized, at: index)
        case .key:
            break
        case .allKeys:
            KeyPainter(coordinator: coordinator).fillAll(with: blockColor.rgb)
        }
    }

    private func resetTarget() {
        colorTarget = nil
        targetStopGradient = nil
        syncLayoutSelection()
    }

    private func syncLayoutSelection() {
        let name: String?
        if case .key(let key)? = colorTarget {
            name = outlineName(for: key)
        } else {
            name = nil
        }
        if deviceSelection.selected != name {
            deviceSelection.selected = name
        }
    }

    private func outlineName(for key: String) -> String? {
        guard let map = coordinator.deviceMap else { return key }
        if map.key(named: key) != nil { return key }
        return map.regionByName[key].flatMap { map.keys(in: $0).first?.name }
    }

    private func stopInteraction(_ index: Int?) {
        guard case .stop(let current)? = colorTarget else { return }
        if let index, index == current { return }
        resetTarget()
    }

    private func isAvailable(_ target: LightingTarget,
                             in lighting: Profile.Lighting) -> Bool {
        switch target {
        case .key, .allKeys:
            return isCustomFrame
        case .color(.primary):
            return lighting.effect.usesColor1
        case .color(.secondary):
            return lighting.effect.usesColor2
        case .color(.fireCold), .color(.fireHot):
            return lighting.effect.isFire
        case .color(.tidalFirst):
            guard case .tidal(let settings) = lighting.effect else { return false }
            return settings.colors.first != nil
        case .color(.tidalSecond):
            guard case .tidal(let settings) = lighting.effect else { return false }
            return settings.colors.second != nil
        case .stop(let index):
            return gradientStops(of: lighting)?.indices.contains(index) ?? false
        }
    }

    private func currentColor(of target: LightingTarget,
                              in lighting: Profile.Lighting) -> RGB {
        switch target {
        case .key(let name):
            guard case .customFrame(let keyColors) = lighting.effect else { return .black }
            return keyColors.colors[name] ?? .black
        case .allKeys:
            return .black
        case .color(let field):
            return EffectSettingsView.color(of: field, in: lighting)
        case .stop(let index):
            guard let stops = gradientStops(of: lighting),
                  stops.indices.contains(index) else { return .black }
            return stops[index].color
        }
    }

    private func gradientStops(of lighting: Profile.Lighting) -> [GradientStop]? {
        switch lighting.effect {
        case .wheel(let settings): return settings.gradient.stops
        case .wave2(let settings): return settings.gradient.stops
        case .off, .staticColor, .breathing, .spectrum, .wave, .reactive,
             .starlight, .customFrame, .fire, .tidal:
            return nil
        }
    }

    private func stopGradient(of lighting: Profile.Lighting) -> Gradient? {
        switch lighting.effect {
        case .wheel(let settings): return settings.gradient
        case .wave2(let settings): return settings.gradient
        case .off, .staticColor, .breathing, .spectrum, .wave, .reactive,
             .starlight, .customFrame, .fire, .tidal:
            return nil
        }
    }

    private func writeBlockColor(_ rgb: RGB) {
        guard let target = colorTarget else { return }
        switch target {
        case .key(let name):
            KeyPainter(coordinator: coordinator).paint(name, with: rgb)
        case .allKeys:
            KeyPainter(coordinator: coordinator).fillAll(with: rgb)
        case .color(let field):
            EffectSettingsView.writeColor(rgb, to: field, coordinator: coordinator)
        case .stop(let index):
            writeStopColor(rgb, at: index)
        }
    }

    private func writeStopColor(_ rgb: RGB, at index: Int) {
        coordinator.editLighting { profile in
            switch profile.effect {
            case .wheel(let current):
                guard current.gradient.stops.indices.contains(index) else { return }
                profile.effect = .wheel(current.withEditedGradient(
                    current.gradient.settingColor(rgb, ofStopAt: index)))
            case .wave2(var settings):
                guard settings.gradient.stops.indices.contains(index) else { return }
                settings.gradient = settings.gradient.settingColor(rgb, ofStopAt: index)
                settings.customGradient = settings.gradient
                profile.effect = .wave2(settings)
            case .off, .staticColor, .breathing, .spectrum, .wave, .reactive,
                 .starlight, .customFrame, .fire, .tidal:
                break
            }
        }
        targetStopGradient = coordinator.resolvedProfile.flatMap { stopGradient(of: $0.lighting) }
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
}

private struct LightingLayoutView: View {
    let preview: LightingPreviewModel
    let map: DeviceMap
    let bindings: [String: Action]
    let accent: Color
    let ink: Color
    let selection: KeySelection
    let onPaint: ((String, CGPoint) -> Void)?
    let canvasZoom: CGFloat
    let gridTransform: LEDGridTransform?
    let centerPoint: EffectCenter?
    let onCenterChange: ((EffectCenter) -> Void)?

    @State private var previewEnabled = false

    var body: some View {
        DeviceLayoutView(map: map,
                         bindings: bindings,
                         accent: accent,
                         ink: ink,
                         selection: selection,
                         previewEnabled: previewEnabled,
                         makeFillLayer: { transform in
                             AnyView(PreviewFillLayer(preview: preview,
                                                      map: map,
                                                      transform: transform))
                         },
                         onPaint: onPaint,
                         canvasZoom: canvasZoom,
                         gridTransform: gridTransform,
                         centerPoint: centerPoint,
                         onCenterChange: onCenterChange)
            .onReceive(preview.$ledColors) { colors in
                let enabled = colors != nil
                if enabled != previewEnabled {
                    previewEnabled = enabled
                }
            }
    }
}

private struct LightingPreviewSlot: View {
    @ObservedObject var preview: LightingPreviewModel

    var body: some View {
        switch preview.status {
        case .exact:
            EmptyView()
        case .approximate:
            Text(String(localized: "Approximate preview"))
                .font(.system(size: Metrics.lightingPreviewFontSize))
                .foregroundStyle(Theme.mutedText)
        case .unavailable:
            Text(String(localized: "No preview: the lighting is not running"))
                .font(.system(size: Metrics.lightingPreviewFontSize))
                .foregroundStyle(Theme.mutedText)
        }
    }
}
