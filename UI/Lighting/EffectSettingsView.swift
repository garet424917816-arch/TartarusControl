import SwiftUI

struct EffectSettingsView: View {
    @ObservedObject var coordinator: WindowModel

    let selectedTarget: LightingTarget?
    let onSelectTarget: (LightingTarget) -> Void
    let onStopInteraction: (Int?) -> Void

    @Environment(\.ink) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.lightingHeaderSpacing) {
            if let lighting = coordinator.resolvedProfile?.lighting {
                let effect = lighting.effect

                Text(effect.localizedTitle)
                    .lightingCardTitle()

                VStack(alignment: .leading, spacing: Metrics.lightingSectionSpacing) {
                    if effect.usesRandom, !isTidal(effect) {
                        modeSection(lighting, effect)
                    }
                    if effect.usesDuration {
                        durationSection(lighting, effect)
                    }
                    directionSection(lighting, effect)
                    if effect.usesColor1, !isTidal(effect) {
                        colorSection(lighting)
                    }
                    if effect.usesColor2, !isTidal(effect) {
                        secondColorSection(lighting)
                    }
                    speedSection(lighting, effect)
                    fireSection(lighting, effect)
                    wheelSection(lighting, effect)
                    tidalSection(lighting, effect)
                    wave2Section(lighting, effect)

                    if !hasParameters(effect) {
                        Text(String(localized: "This effect has no parameters."))
                            .lightingNote()
                    }
                }
            } else {
                Text(String(localized: "No profile. Nothing to light up."))
                    .lightingNote()
            }
        }
        .lightingCard()
    }

    private func hasParameters(_ effect: Profile.Lighting.Effect) -> Bool {
        effect.usesColor1 || effect.usesRandom || effect.usesDuration
            || direction(of: effect) != nil || speed(of: effect) != nil
            || effect.isFire || isWheel(effect) || isTidal(effect) || isWave2(effect)
    }

    private func isTidal(_ effect: Profile.Lighting.Effect) -> Bool {
        if case .tidal = effect { return true }
        return false
    }

    private func isWheel(_ effect: Profile.Lighting.Effect) -> Bool {
        if case .wheel = effect { return true }
        return false
    }

    private func isWave2(_ effect: Profile.Lighting.Effect) -> Bool {
        if case .wave2 = effect { return true }
        return false
    }

    @ViewBuilder
    private func colorSection(_ lighting: Profile.Lighting) -> some View {
        field(String(localized: "Color 1")) {
            HStack(spacing: Metrics.colorPairSpacing) {
                swatch(lighting)
                    .contentShape(Rectangle())
                    .onTapGesture { onSelectTarget(.color(.primary)) }
                ColorSwatchButton(
                    color: displayColor(lighting.displayColor),
                    isSelected: selectedTarget == .color(.primary),
                    isDisabled: coordinator.store.isReadOnly,
                    onSelect: { onSelectTarget(.color(.primary)) })
            }
        }
    }

    private func swatch(_ color: RGB, brightness: UInt8) -> some View {
        let scale = Double(brightness) / 255
        return RoundedRectangle(cornerRadius: Metrics.colorSwatchRadius)
            .fill(Color(.sRGB,
                        red: Double(color.red) / 255 * scale,
                        green: Double(color.green) / 255 * scale,
                        blue: Double(color.blue) / 255 * scale))
            .frame(width: Metrics.colorSwatchWidth, height: Metrics.colorSwatchHeight)
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.colorSwatchRadius)
                    .strokeBorder(Theme.colorSwatchOutline,
                                  lineWidth: Metrics.colorSwatchOutlineWidth)
            )
    }

    private func swatch(_ lighting: Profile.Lighting) -> some View {
        swatch(lighting.displayColor, brightness: lighting.brightness)
    }

    @ViewBuilder
    private func secondColorSection(_ lighting: Profile.Lighting) -> some View {
        field(String(localized: "Color 2")) {
            let current = Self.colorsPair(lighting.effect)?.second ?? RGB.black
            VStack(alignment: .leading, spacing: Metrics.effectButtonSpacing) {
                HStack(spacing: Metrics.colorPairSpacing) {
                    swatch(current, brightness: lighting.brightness)
                        .contentShape(Rectangle())
                        .onTapGesture { onSelectTarget(.color(.secondary)) }
                    ColorSwatchButton(
                        color: displayColor(current),
                        isSelected: selectedTarget == .color(.secondary),
                        isDisabled: coordinator.store.isReadOnly,
                        onSelect: { onSelectTarget(.color(.secondary)) })
                }
                Button {
                    coordinator.editLighting { profile in
                        guard let colors = Self.colorsPair(profile.effect) else { return }
                        profile.effect = Self.replacingColors(
                            profile.effect, with: removingSecondColor(from: colors))
                    }
                } label: {
                    Text(String(localized: "No second color"))
                        .lineLimit(1)
                        .minimumScaleFactor(Metrics.effectSegmentMinTextScale)
                }
                .buttonStyle(PanelButtonStyle(hoverLightens: true))
                .disabled(coordinator.store.isReadOnly)
            }
        }
    }

    @ViewBuilder
    private func modeSection(_ lighting: Profile.Lighting, _ effect: Profile.Lighting.Effect) -> some View {
        field(String(localized: "Colors")) {
            segmentedRow(modeBinding(lighting), options: ColorMode.allCases) { mode in
                mode.title
            }
        }
    }

    private func segmentedRow<Value: Hashable>(_ selection: Binding<Value>,
                                               options: [Value],
                                               title: @escaping (Value) -> String) -> some View {
        let columnCount = options.count > Self.segmentRowLimit ? 2 : options.count
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(),
                                                           spacing: Metrics.effectButtonSpacing),
                                       count: max(columnCount, 1)),
                         spacing: Metrics.effectButtonSpacing) {
            ForEach(options, id: \.self) { value in
                let isOn = value == selection.wrappedValue
                Button {
                    selection.wrappedValue = value
                } label: {
                    Text(title(value))
                        .font(.system(size: Metrics.effectChoiceFontSize))
                        .lineLimit(1)
                        .minimumScaleFactor(Metrics.effectSegmentMinTextScale)
                        .padding(.horizontal, Metrics.effectChoicePaddingH)
                        .frame(maxWidth: .infinity, minHeight: Metrics.effectSegmentButtonHeight)
                }
                .buttonStyle(EffectButtonStyle(selected: isOn))
            }
        }
        .disabled(coordinator.store.isReadOnly)
    }

    private static let segmentRowLimit = 3

    private func modeBinding(_ lighting: Profile.Lighting) -> Binding<ColorMode> {
        Binding(
            get: { ColorMode(pair: Self.colorsPair(lighting.effect) ?? .random) },
            set: { newMode in
                coordinator.editLighting { profile in
                    guard let colors = Self.colorsPair(profile.effect) else { return }
                    let updated = pair(colors, changingModeTo: newMode, fallback: profile.displayColor)
                    profile.effect = Self.replacingColors(profile.effect, with: updated)
                }
            }
        )
    }

    @ViewBuilder
    private func durationSection(_ lighting: Profile.Lighting, _ effect: Profile.Lighting.Effect) -> some View {
        field(String(localized: "Duration")) {
            if case .reactive = effect {
                segmentedRow(reactiveDurationBinding(lighting),
                             options: ReactiveDuration.allCases) { value in
                    title(value)
                }
            }
            if case .starlight = effect {
                segmentedRow(starlightDurationBinding(lighting),
                             options: StarlightDuration.allCases) { value in
                    title(value)
                }
            }
        }
    }

    private func reactiveDurationBinding(_ lighting: Profile.Lighting) -> Binding<ReactiveDuration> {
        Binding(
            get: {
                guard case .reactive(_, let duration) = lighting.effect else { return .mediumShort }
                return duration
            },
            set: { newValue in
                coordinator.editLighting { profile in
                    guard case .reactive(let color, _) = profile.effect else { return }
                    profile.effect = .reactive(color: color, duration: newValue)
                }
            }
        )
    }

    private func starlightDurationBinding(_ lighting: Profile.Lighting) -> Binding<StarlightDuration> {
        Binding(
            get: {
                guard case .starlight(_, let duration) = lighting.effect else { return .medium }
                return duration
            },
            set: { newValue in
                coordinator.editLighting { profile in
                    guard case .starlight(let colors, _) = profile.effect else { return }
                    profile.effect = .starlight(colors: colors, duration: newValue)
                }
            }
        )
    }

    private func title(_ duration: ReactiveDuration) -> String {
        switch duration {
        case .short: return String(localized: "Short")
        case .mediumShort: return String(localized: "Med-short")
        case .medium: return String(localized: "Medium")
        case .long: return String(localized: "Long")
        }
    }

    private func title(_ duration: StarlightDuration) -> String {
        switch duration {
        case .short: return String(localized: "Short")
        case .medium: return String(localized: "Medium")
        case .long: return String(localized: "Long")
        }
    }

    @ViewBuilder
    private func directionSection(_ lighting: Profile.Lighting, _ effect: Profile.Lighting.Effect) -> some View {
        if let current = direction(of: effect) {
            field(String(localized: "Direction")) {
                HStack(spacing: Metrics.effectButtonSpacing) {
                    directionButton(.left, symbol: "←", current: current)
                    directionButton(.right, symbol: "→", current: current)
                }
            }
        }
    }

    private func directionButton(_ value: HorizontalDirection,
                                 symbol: String,
                                 current: HorizontalDirection) -> some View {
        let isOn = current == value
        return Button {
            coordinator.editLighting { profile in
                profile.effect = replacingDirection(profile.effect, with: value)
            }
        } label: {
            Text(String(localized: String.LocalizationValue(stringLiteral: symbol)))
                .font(.system(size: Metrics.effectArrowFontSize, weight: .medium))
                .frame(width: Metrics.effectArrowWidth, height: Metrics.effectArrowHeight)
        }
        .buttonStyle(EffectButtonStyle(selected: isOn))
        .disabled(coordinator.store.isReadOnly)
    }

    @ViewBuilder
    private func speedSection(_ lighting: Profile.Lighting, _ effect: Profile.Lighting.Effect) -> some View {
        if let current = speed(of: effect) {
            field(String(localized: "Speed")) {
                MarkedSlider(value: speedBinding(current),
                             range: Double(Profile.Lighting.fastestSpeed)...Double(Profile.Lighting.slowestSpeed),
                             leadingLabel: "slower",
                             trailingLabel: "faster")
                    .disabled(coordinator.store.isReadOnly)
            }
        }
    }

    private func speedBinding(_ current: UInt8) -> Binding<Double> {
        Binding(
            get: { displayedSpeed(liveWaveSpeed(current)) },
            set: { newValue in
                let clamped = Profile.Lighting.clampSpeed(speedByte(newValue))
                guard clamped != liveWaveSpeed(current) else { return }
                coordinator.editLighting { profile in
                    guard case .wave(let direction, _) = profile.effect else { return }
                    profile.effect = .wave(direction: direction, speed: clamped)
                }
            }
        )
    }

    private func displayedSpeed(_ byte: UInt8) -> Double {
        Double(Profile.Lighting.fastestSpeed) + Double(Profile.Lighting.slowestSpeed) - Double(byte)
    }

    private func speedByte(_ displayed: Double) -> UInt8 {
        let mirrored = Double(Profile.Lighting.fastestSpeed)
            + Double(Profile.Lighting.slowestSpeed) - displayed
        return UInt8(mirrored.rounded())
    }

    @ViewBuilder
    private func fireSection(_ lighting: Profile.Lighting, _ effect: Profile.Lighting.Effect) -> some View {
        if case .fire(let settings) = effect {
            field(String(localized: "Speed")) {
                MarkedSlider(value: fireSpeedBinding(settings), range: 0...1,
                             leadingLabel: "slower",
                             trailingLabel: "faster")
                    .disabled(coordinator.store.isReadOnly)
            }
            field(String(localized: "Intensity")) {
                MarkedSlider(value: fireIntensityBinding(settings), range: 0...1,
                             leadingLabel: "calm",
                             trailingLabel: "intense")
                    .disabled(coordinator.store.isReadOnly)
            }
            field(String(localized: "Cold")) {
                HStack(spacing: Metrics.colorPairSpacing) {
                    swatch(settings.cold, brightness: lighting.brightness)
                        .contentShape(Rectangle())
                        .onTapGesture { onSelectTarget(.color(.fireCold)) }
                    ColorSwatchButton(
                        color: displayColor(settings.cold),
                        isSelected: selectedTarget == .color(.fireCold),
                        isDisabled: coordinator.store.isReadOnly,
                        onSelect: { onSelectTarget(.color(.fireCold)) })
                }
            }
            field(String(localized: "Hot")) {
                HStack(spacing: Metrics.colorPairSpacing) {
                    swatch(settings.hot, brightness: lighting.brightness)
                        .contentShape(Rectangle())
                        .onTapGesture { onSelectTarget(.color(.fireHot)) }
                    ColorSwatchButton(
                        color: displayColor(settings.hot),
                        isSelected: selectedTarget == .color(.fireHot),
                        isDisabled: coordinator.store.isReadOnly,
                        onSelect: { onSelectTarget(.color(.fireHot)) })
                }
            }
        }
    }

    private func fireSpeedBinding(_ settings: FireSettings) -> Binding<Double> {
        Binding(
            get: {
                FireSettings.sliderPosition(forStepInterval: liveFire(settings).stepInterval)
            },
            set: { newValue in
                let live = liveFire(settings)
                let next = FireSettings(
                    stepInterval: FireSettings.stepInterval(forSliderPosition: newValue),
                    cold: live.cold, hot: live.hot, intensity: live.intensity)
                guard next != live else { return }
                coordinator.editLighting { profile in
                    guard case .fire(let current) = profile.effect else { return }
                    profile.effect = .fire(FireSettings(
                        stepInterval: next.stepInterval,
                        cold: current.cold, hot: current.hot,
                        intensity: current.intensity))
                }
            }
        )
    }

    private func fireIntensityBinding(_ settings: FireSettings) -> Binding<Double> {
        Binding(
            get: { liveFire(settings).intensity },
            set: { newValue in
                let live = liveFire(settings)
                let next = FireSettings(stepInterval: live.stepInterval,
                                        cold: live.cold, hot: live.hot,
                                        intensity: newValue)
                guard next != live else { return }
                coordinator.editLighting { profile in
                    guard case .fire(let current) = profile.effect else { return }
                    profile.effect = .fire(FireSettings(
                        stepInterval: current.stepInterval,
                        cold: current.cold, hot: current.hot,
                        intensity: next.intensity))
                }
            }
        )
    }

    @ViewBuilder
    private func wheelSection(_ lighting: Profile.Lighting, _ effect: Profile.Lighting.Effect) -> some View {
        if case .wheel(let settings) = effect {
            field(String(localized: "Speed")) {
                MarkedSlider(value: wheelSpeedSliderBinding(settings), range: 0...360, step: 1,
                             leadingLabel: "slower", trailingLabel: "faster",
                             numberField: wheelSpeedFieldBinding(settings))
                    .disabled(coordinator.store.isReadOnly)
            }
            field(String(localized: "Direction")) {
                VStack(spacing: Metrics.effectButtonSpacing) {
                    wheelDirectionButton(counterclockwise: false, current: settings.counterclockwise)
                    wheelDirectionButton(counterclockwise: true, current: settings.counterclockwise)
                }
            }
            field(String(localized: "Colors")) {
                HStack(spacing: Metrics.effectButtonSpacing) {
                    ForEach(Array(Gradient.patterns.enumerated()), id: \.offset) { _, pattern in
                        patternButton(pattern: pattern, settings: settings)
                    }
                    if let custom = settings.customGradient {
                        patternButton(pattern: custom, settings: settings)
                    }
                }
            }
            field(String(localized: "Gradient")) {
                let coordinator = coordinator
                GradientEditor(gradient: settings.gradient,
                               isReadOnly: coordinator.store.isReadOnly,
                               selectedTarget: selectedTarget,
                               onSelectTarget: onSelectTarget,
                               onStopInteraction: onStopInteraction) { edited in
                    Self.applyEditedGradient(edited, coordinator: coordinator)
                }
            }
            resetDefaultsButton { resetWheelDefaults() }
        }
    }

    private static func applyEditedGradient(_ gradient: Gradient,
                                            coordinator: WindowModel) {
        coordinator.editLighting { profile in
            guard case .wheel(let current) = profile.effect else { return }
            profile.effect = .wheel(current.withEditedGradient(gradient))
        }
    }

    private func resetWheelDefaults() {
        coordinator.editLighting { profile in
            guard case .wheel(let current) = profile.effect else { return }
            var reset = WheelSettings.default
            reset.customGradient = current.customGradient
            profile.effect = .wheel(reset)
        }
    }

    private func wheelSpeedSliderBinding(_ settings: WheelSettings) -> Binding<Double> {
        Binding(
            get: { Double(liveWheel(settings).speed) },
            set: { newValue in
                setWheelSpeed(sliderValue(newValue, fallback: settings.speed))
            }
        )
    }

    private func wheelSpeedFieldBinding(_ settings: WheelSettings) -> Binding<Int> {
        Binding(get: { liveWheel(settings).speed }, set: { setWheelSpeed($0) })
    }

    private func setWheelSpeed(_ speed: Int) {
        coordinator.editLighting { profile in
            guard case .wheel(let current) = profile.effect else { return }
            profile.effect = .wheel(WheelSettings(speed: speed,
                                                  gradient: current.gradient,
                                                  customGradient: current.customGradient,
                                                  counterclockwise: current.counterclockwise,
                                                  center: current.center))
        }
    }

    private func wheelDirectionButton(counterclockwise: Bool, current: Bool) -> some View {
        let isOn = counterclockwise == current
        let key = counterclockwise ? "Counterclockwise" : "Clockwise"
        return Button {
            coordinator.editLighting { profile in
                guard case .wheel(let settings) = profile.effect else { return }
                profile.effect = .wheel(WheelSettings(speed: settings.speed,
                                                      gradient: settings.gradient,
                                                      customGradient: settings.customGradient,
                                                      counterclockwise: counterclockwise,
                                                      center: settings.center))
            }
        } label: {
            Text(String(localized: String.LocalizationValue(key)))
                .font(.system(size: Metrics.effectChoiceFontSize))
                .lineLimit(1)
                .minimumScaleFactor(Metrics.effectSegmentMinTextScale)
                .padding(.horizontal, Metrics.effectChoicePaddingH)
                .frame(maxWidth: .infinity, minHeight: Metrics.effectSegmentButtonHeight)
        }
        .buttonStyle(EffectButtonStyle(selected: isOn))
        .disabled(coordinator.store.isReadOnly)
    }

    private func patternButton(pattern: Gradient, settings: WheelSettings) -> some View {
        let isOn = settings.gradient == pattern
        return Button {
            coordinator.editLighting { profile in
                guard case .wheel(let current) = profile.effect else { return }
                profile.effect = .wheel(WheelSettings(speed: current.speed,
                                                      gradient: pattern,
                                                      customGradient: current.customGradient,
                                                      counterclockwise: current.counterclockwise,
                                                      center: current.center))
            }
        } label: {
            RoundedRectangle(cornerRadius: Metrics.effectPatternRadius)
                .fill(LinearGradient(gradient: gradientSwatch(pattern),
                                     startPoint: .leading, endPoint: .trailing))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(Metrics.effectPatternPadding)
                .frame(height: Metrics.effectSegmentButtonHeight)
        }
        .buttonStyle(EffectButtonStyle(selected: isOn, isPattern: true))
        .disabled(coordinator.store.isReadOnly)
    }

    private func gradientSwatch(_ gradient: Gradient) -> SwiftUI.Gradient {
        SwiftUI.Gradient(stops: gradient.stops.map {
            SwiftUI.Gradient.Stop(color: displayColor($0.color), location: CGFloat($0.position))
        })
    }

    @ViewBuilder
    private func tidalSection(_ lighting: Profile.Lighting, _ effect: Profile.Lighting.Effect) -> some View {
        if case .tidal(let settings) = effect {
            field(String(localized: "Speed")) {
                MarkedSlider(value: tidalSpeedSliderBinding(settings), range: 0...50, step: 1,
                             leadingLabel: "slower", trailingLabel: "faster",
                             numberField: tidalSpeedFieldBinding(settings))
                    .disabled(coordinator.store.isReadOnly)
            }
            field(String(localized: "Colors")) {
                segmentedRow(tidalModeBinding(settings), options: TidalMode.allCases) { $0.title }
            }
            field(String(localized: "Direction")) {
                HStack(spacing: Metrics.effectButtonSpacing) {
                    tidalDirectionButton(inward: false, current: settings.inward)
                    tidalDirectionButton(inward: true, current: settings.inward)
                }
            }
            field(String(localized: "Color 1")) {
                HStack(spacing: Metrics.colorPairSpacing) {
                    swatch(Self.tidalFirstColor(settings), brightness: lighting.brightness)
                        .contentShape(Rectangle())
                        .onTapGesture { onSelectTarget(.color(.tidalFirst)) }
                    ColorSwatchButton(
                        color: displayColor(Self.tidalFirstColor(settings)),
                        isSelected: selectedTarget == .color(.tidalFirst),
                        isDisabled: coordinator.store.isReadOnly || isRandomTidal(settings),
                        onSelect: { onSelectTarget(.color(.tidalFirst)) })
                }
            }
            field(String(localized: "Color 2")) {
                HStack(spacing: Metrics.colorPairSpacing) {
                    swatch(Self.tidalSecondColor(settings), brightness: lighting.brightness)
                        .contentShape(Rectangle())
                        .onTapGesture { onSelectTarget(.color(.tidalSecond)) }
                    ColorSwatchButton(
                        color: displayColor(Self.tidalSecondColor(settings)),
                        isSelected: selectedTarget == .color(.tidalSecond),
                        isDisabled: coordinator.store.isReadOnly || isRandomTidal(settings),
                        onSelect: { onSelectTarget(.color(.tidalSecond)) })
                }
            }
            resetDefaultsButton { resetTidalDefaults() }
        }
    }

    private func resetTidalDefaults() {
        coordinator.editLighting { profile in
            guard case .tidal = profile.effect else { return }
            profile.effect = .tidal(TidalSettings.default)
        }
    }

    private func resetDefaultsButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(String(localized: "Reset to Defaults"))
        }
        .buttonStyle(PanelButtonStyle(hoverLightens: true))
        .disabled(coordinator.store.isReadOnly)
    }

    private func tidalSpeedSliderBinding(_ settings: TidalSettings) -> Binding<Double> {
        Binding(
            get: { Double(liveTidal(settings).speed) },
            set: { newValue in
                setTidalSpeed(sliderValue(newValue, fallback: settings.speed))
            }
        )
    }

    private func tidalSpeedFieldBinding(_ settings: TidalSettings) -> Binding<Int> {
        Binding(get: { liveTidal(settings).speed }, set: { setTidalSpeed($0) })
    }

    private func setTidalSpeed(_ speed: Int) {
        coordinator.editLighting { profile in
            guard case .tidal(let current) = profile.effect else { return }
            profile.effect = .tidal(TidalSettings(speed: speed,
                                                  colors: current.colors,
                                                  inward: current.inward,
                                                  center: current.center))
        }
    }

    private func tidalModeBinding(_ settings: TidalSettings) -> Binding<TidalMode> {
        Binding(
            get: { isRandomTidal(settings) ? .random : .two },
            set: { mode in
                coordinator.editLighting { profile in
                    guard case .tidal(let current) = profile.effect else { return }
                    let colors: ColorPair
                    switch mode {
                    case .random:
                        colors = .random
                    case .two:
                        let first = current.colors.first ?? Self.tidalFirstColor(TidalSettings.default)
                        let second = current.colors.second ?? TidalSettings.defaultSecond
                        colors = .two(first, second)
                    }
                    profile.effect = .tidal(TidalSettings(speed: current.speed,
                                                          colors: colors,
                                                          inward: current.inward,
                                                          center: current.center))
                }
            }
        )
    }

    private func tidalDirectionButton(inward: Bool, current: Bool) -> some View {
        let isOn = inward == current
        let symbol = inward ? "→←" : "↔"
        return Button {
            coordinator.editLighting { profile in
                guard case .tidal(let settings) = profile.effect else { return }
                profile.effect = .tidal(TidalSettings(speed: settings.speed,
                                                      colors: settings.colors,
                                                      inward: inward,
                                                      center: settings.center))
            }
        } label: {
            Text(String(localized: String.LocalizationValue(symbol)))
                .font(.system(size: Metrics.effectArrowFontSize, weight: .medium))
                .frame(width: Metrics.effectArrowWidth, height: Metrics.effectArrowHeight)
        }
        .buttonStyle(EffectButtonStyle(selected: isOn))
        .disabled(coordinator.store.isReadOnly)
    }

    private static func tidalFirstColor(_ settings: TidalSettings) -> RGB {
        settings.colors.first ?? RGB(red: 0, green: 255, blue: 0)
    }

    private static func tidalSecondColor(_ settings: TidalSettings) -> RGB {
        settings.colors.second ?? TidalSettings.defaultSecond
    }

    private func isRandomTidal(_ settings: TidalSettings) -> Bool {
        if case .random = settings.colors { return true }
        return false
    }

    @ViewBuilder
    private func wave2Section(_ lighting: Profile.Lighting, _ effect: Profile.Lighting.Effect) -> some View {
        if case .wave2(let settings) = effect {
            field(String(localized: "Colors")) {
                HStack(spacing: Metrics.effectButtonSpacing) {
                    ForEach(Array(Gradient.patterns.enumerated()), id: \.offset) { _, pattern in
                        wave2PatternButton(pattern: pattern, settings: settings)
                    }
                    if let custom = settings.customGradient {
                        wave2PatternButton(pattern: custom, settings: settings)
                    }
                }
            }
            field(String(localized: "Gradient")) {
                let coordinator = coordinator
                GradientEditor(gradient: settings.gradient,
                               isReadOnly: coordinator.store.isReadOnly,
                               selectedTarget: selectedTarget,
                               onSelectTarget: onSelectTarget,
                               onStopInteraction: onStopInteraction) { edited in
                    Self.applyWave2Gradient(edited, coordinator: coordinator)
                }
            }
            field(String(localized: "Speed")) {
                VStack(alignment: .leading, spacing: Metrics.lightingFieldSpacing) {
                    MarkedSlider(value: wave2SpeedSliderBinding(settings),
                                 range: 0...50, step: 1,
                                 leadingLabel: "slower", trailingLabel: "faster",
                                 numberField: wave2SpeedFieldBinding(settings))
                        .disabled(coordinator.store.isReadOnly)
                    wave2NumberStepper(caption: String(localized: "Pause (seconds)"),
                                       value: wave2PauseFieldBinding(settings), range: 0...60)
                }
            }
            field(String(localized: "Width (%)")) {
                VStack(alignment: .leading, spacing: Metrics.lightingFieldSpacing) {
                    MarkedSlider(value: wave2WidthSliderBinding(settings),
                                 range: 10...400, step: 1,
                                 leadingLabel: "narrow", trailingLabel: "wide",
                                 numberField: wave2WidthFieldBinding(settings))
                        .disabled(coordinator.store.isReadOnly)
                    Toggle(isOn: wave2SplitBinding(settings)) {
                        Text(String(localized: "Split"))
                    }
                    .toggleStyle(AutoSwitchToggleStyle())
                    .disabled(coordinator.store.isReadOnly)
                }
            }
            field(String(localized: "Angle (°)")) {
                HStack(spacing: Metrics.colorBlockSpacing) {
                    AngleDial(angle: wave2AngleBinding(settings),
                              isReadOnly: coordinator.store.isReadOnly)
                    wave2NumberStepper(caption: nil,
                                       value: wave2AngleFieldBinding(settings), range: 0...359)
                }
            }
            resetDefaultsButton { resetWave2Defaults() }
        }
    }

    @ViewBuilder
    private func wave2NumberStepper(caption: String?, value: Binding<Int>,
                                    range: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading, spacing: Metrics.lightingFieldSpacing) {
            if let caption {
                Text(caption)
                    .lightingFieldCaption()
            }
            HStack(spacing: Metrics.numberFieldStepperSpacing) {
                NumberField(value: value, ink: ink)
                    .frame(width: Metrics.sliderNumberFieldWidth)
                    .disabled(coordinator.store.isReadOnly)
                NumberStepper(value: value, range: range)
                    .disabled(coordinator.store.isReadOnly)
            }
        }
    }

    private static func applyWave2Gradient(_ gradient: Gradient,
                                           coordinator: WindowModel) {
        updateWave2(coordinator) { settings in
            settings.gradient = gradient
            settings.customGradient = gradient
        }
    }

    private func resetWave2Defaults() {
        coordinator.editLighting { profile in
            guard case .wave2(let current) = profile.effect else { return }
            var reset = Wave2Settings.default
            reset.customGradient = current.customGradient
            profile.effect = .wave2(reset)
        }
    }

    private func updateWave2(_ transform: (inout Wave2Settings) -> Void) {
        Self.updateWave2(coordinator, transform)
    }

    private static func updateWave2(_ coordinator: WindowModel,
                                    _ transform: (inout Wave2Settings) -> Void) {
        coordinator.editLighting { profile in
            guard case .wave2(var settings) = profile.effect else { return }
            transform(&settings)
            profile.effect = .wave2(settings)
        }
    }

    private func liveWaveSpeed(_ fallback: UInt8) -> UInt8 {
        if case .wave(_, let speed) = coordinator.resolvedProfile?.lighting.effect {
            return speed
        }
        return fallback
    }

    private func liveFire(_ fallback: FireSettings) -> FireSettings {
        if case .fire(let settings) = coordinator.resolvedProfile?.lighting.effect {
            return settings
        }
        return fallback
    }

    private func liveWheel(_ fallback: WheelSettings) -> WheelSettings {
        if case .wheel(let settings) = coordinator.resolvedProfile?.lighting.effect {
            return settings
        }
        return fallback
    }

    private func liveTidal(_ fallback: TidalSettings) -> TidalSettings {
        if case .tidal(let settings) = coordinator.resolvedProfile?.lighting.effect {
            return settings
        }
        return fallback
    }

    private func wave2Settings() -> Wave2Settings? {
        guard case .wave2(let settings) = coordinator.resolvedProfile?.lighting.effect else {
            return nil
        }
        return settings
    }

    private func wave2SpeedSliderBinding(_ settings: Wave2Settings) -> Binding<Double> {
        Binding(
            get: { Double(wave2Settings()?.speed ?? settings.speed) },
            set: { newValue in
                let fallback = wave2Settings()?.speed ?? settings.speed
                updateWave2 {
                    $0.speed = Wave2Settings.clampSpeed(
                        sliderValue(newValue, fallback: fallback))
                }
            }
        )
    }

    private func wave2SpeedFieldBinding(_ settings: Wave2Settings) -> Binding<Int> {
        Binding(
            get: { wave2Settings()?.speed ?? settings.speed },
            set: { newValue in updateWave2 { $0.speed = Wave2Settings.clampSpeed(newValue) } }
        )
    }

    private func wave2PauseFieldBinding(_ settings: Wave2Settings) -> Binding<Int> {
        Binding(
            get: { wave2Settings()?.pauseSeconds ?? settings.pauseSeconds },
            set: { newValue in updateWave2 { $0.pauseSeconds = Wave2Settings.clampPause(newValue) } }
        )
    }

    private func wave2WidthSliderBinding(_ settings: Wave2Settings) -> Binding<Double> {
        Binding(
            get: { Double(wave2Settings()?.width ?? settings.width) },
            set: { newValue in
                let fallback = wave2Settings()?.width ?? settings.width
                updateWave2 {
                    $0.width = Wave2Settings.clampWidth(
                        sliderValue(newValue, fallback: fallback))
                }
            }
        )
    }

    private func wave2WidthFieldBinding(_ settings: Wave2Settings) -> Binding<Int> {
        Binding(
            get: { wave2Settings()?.width ?? settings.width },
            set: { newValue in updateWave2 { $0.width = Wave2Settings.clampWidth(newValue) } }
        )
    }

    private func wave2SplitBinding(_ settings: Wave2Settings) -> Binding<Bool> {
        Binding(
            get: { wave2Settings()?.split ?? settings.split },
            set: { newValue in updateWave2 { $0.split = newValue } }
        )
    }

    private func wave2AngleBinding(_ settings: Wave2Settings) -> Binding<Int> {
        Binding(
            get: { wave2Settings()?.angle ?? settings.angle },
            set: { newValue in updateWave2 { $0.angle = Wave2Settings.normalizeAngle(newValue) } }
        )
    }

    private func wave2AngleFieldBinding(_ settings: Wave2Settings) -> Binding<Int> {
        Binding(
            get: { wave2Settings()?.angle ?? settings.angle },
            set: { newValue in updateWave2 { $0.angle = Wave2Settings.normalizeAngle(newValue) } }
        )
    }

    private func wave2PatternButton(pattern: Gradient, settings: Wave2Settings) -> some View {
        let isOn = settings.gradient == pattern
        return Button {
            updateWave2 { $0.gradient = pattern }
        } label: {
            RoundedRectangle(cornerRadius: Metrics.effectPatternRadius)
                .fill(LinearGradient(gradient: gradientSwatch(pattern),
                                     startPoint: .leading, endPoint: .trailing))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(Metrics.effectPatternPadding)
                .frame(height: Metrics.effectSegmentButtonHeight)
        }
        .buttonStyle(EffectButtonStyle(selected: isOn, isPattern: true))
        .disabled(coordinator.store.isReadOnly)
    }

    private func displayColor(_ color: RGB) -> Color {
        Color(.sRGB,
              red: Double(color.red) / 255,
              green: Double(color.green) / 255,
              blue: Double(color.blue) / 255)
    }

    static func color(of field: LightingColorField,
                      in lighting: Profile.Lighting) -> RGB {
        switch field {
        case .primary:
            return lighting.displayColor
        case .secondary:
            return colorsPair(lighting.effect)?.second ?? RGB.black
        case .fireCold, .fireHot:
            guard case .fire(let settings) = lighting.effect else { return RGB.black }
            return field == .fireCold ? settings.cold : settings.hot
        case .tidalFirst, .tidalSecond:
            guard case .tidal(let settings) = lighting.effect else { return RGB.black }
            return field == .tidalFirst ? tidalFirstColor(settings) : tidalSecondColor(settings)
        }
    }

    static func writeColor(_ color: RGB, to field: LightingColorField,
                           coordinator: WindowModel) {
        coordinator.editLighting { profile in
            switch field {
            case .primary:
                profile.setPrimaryColor(color)
            case .secondary:
                guard let colors = colorsPair(profile.effect) else { return }
                let first = colors.first ?? profile.displayColor
                profile.effect = replacingColors(profile.effect, with: .two(first, color))
            case .fireCold, .fireHot:
                guard case .fire(let current) = profile.effect else { return }
                profile.effect = .fire(FireSettings(
                    stepInterval: current.stepInterval,
                    cold: field == .fireCold ? color : current.cold,
                    hot: field == .fireHot ? color : current.hot,
                    intensity: current.intensity))
            case .tidalFirst, .tidalSecond:
                guard case .tidal(let current) = profile.effect,
                      let first = current.colors.first,
                      let second = current.colors.second else { return }
                let colors: ColorPair = field == .tidalFirst
                    ? .two(color, second)
                    : .two(first, color)
                profile.effect = .tidal(TidalSettings(speed: current.speed, colors: colors,
                                                      inward: current.inward,
                                                      center: current.center))
            }
        }
    }

    private func sliderValue(_ value: Double, fallback: Int) -> Int {
        guard let rounded = Int(exactly: value.rounded()) else { return fallback }
        return rounded
    }

    private func field<Content: View>(_ caption: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metrics.lightingFieldSpacing) {
            Text(caption)
                .lightingFieldCaption()
            content()
        }
    }

    private static func colorsPair(_ effect: Profile.Lighting.Effect) -> ColorPair? {
        switch effect {
        case .breathing(let colors), .starlight(let colors, _):
            return colors
        case .tidal(let settings):
            return settings.colors
        case .off, .staticColor, .spectrum, .wave, .reactive, .customFrame, .fire, .wheel, .wave2:
            return nil
        }
    }

    private static func replacingColors(_ effect: Profile.Lighting.Effect, with colors: ColorPair) -> Profile.Lighting.Effect {
        switch effect {
        case .breathing: return .breathing(colors)
        case .starlight(_, let duration): return .starlight(colors: colors, duration: duration)
        case .tidal(let settings):
            return .tidal(TidalSettings(speed: settings.speed, colors: colors,
                                        inward: settings.inward, center: settings.center))
        case .off, .staticColor, .spectrum, .wave, .reactive, .customFrame, .fire, .wheel, .wave2:
            return effect
        }
    }

    private func removingSecondColor(from pair: ColorPair) -> ColorPair {
        switch pair {
        case .two(let first, _): return .one(first)
        case .random, .one: return pair
        }
    }

    private func pair(_ current: ColorPair, changingModeTo mode: ColorMode, fallback: RGB) -> ColorPair {
        switch mode {
        case .random:
            return .random
        case .one:
            return .one(current.first ?? fallback)
        case .two:
            let first = current.first ?? fallback
            let second = current.second ?? RGB.black
            return .two(first, second)
        }
    }

    private func direction(of effect: Profile.Lighting.Effect) -> HorizontalDirection? {
        switch effect {
        case .wave(let direction, _): return direction
        case .off, .staticColor, .breathing, .spectrum, .reactive, .starlight,
             .customFrame, .fire, .wheel, .tidal, .wave2:
            return nil
        }
    }

    private func replacingDirection(_ effect: Profile.Lighting.Effect,
                                    with direction: HorizontalDirection) -> Profile.Lighting.Effect {
        switch effect {
        case .wave(_, let speed): return .wave(direction: direction, speed: speed)
        case .off, .staticColor, .breathing, .spectrum, .reactive, .starlight,
             .customFrame, .fire, .wheel, .tidal, .wave2:
            return effect
        }
    }

    private func speed(of effect: Profile.Lighting.Effect) -> UInt8? {
        guard case .wave(_, let speed) = effect else { return nil }
        return speed
    }
}

private enum ColorMode: CaseIterable, Identifiable, Hashable {
    case one
    case two
    case random

    var id: Self { self }

    var title: String {
        switch self {
        case .one: return String(localized: "One Color")
        case .two: return String(localized: "Two Colors")
        case .random: return String(localized: "Random")
        }
    }

    init(pair: ColorPair) {
        switch pair {
        case .random: self = .random
        case .one: self = .one
        case .two: self = .two
        }
    }
}

private enum TidalMode: CaseIterable, Identifiable, Hashable {
    case two
    case random

    var id: Self { self }

    var title: String {
        switch self {
        case .two: return String(localized: "Two Colors")
        case .random: return String(localized: "Random")
        }
    }
}
