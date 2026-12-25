import SwiftUI

struct KeyReactionCard: View {
    @ObservedObject var coordinator: WindowModel

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.lightingHeaderSpacing) {
            if let lighting = coordinator.resolvedProfile?.lighting {
                let supported = lighting.effect.supportsKeyReaction
                Toggle(isOn: enabledBinding()) {
                    Text(String(localized: "Key ripples"))
                }
                .toggleStyle(AutoSwitchToggleStyle(
                    fillsWidth: true,
                    labelFont: .system(size: Metrics.lightingCardTitleFontSize,
                                       weight: .semibold),
                    labelColor: Theme.secondaryText))
                .disabled(!supported || coordinator.store.isReadOnly)

                if !supported {
                    Text(String(localized: "Ripples do not work with this effect"))
                        .lightingNote()
                } else if lighting.activeKeyReaction != nil {
                    controls(lighting)
                }
            } else {
                Text(String(localized: "No profile. Nothing to light up."))
                    .lightingNote()
            }
        }
        .lightingCard()
    }

    private func controls(_ lighting: Profile.Lighting) -> some View {
        VStack(alignment: .leading, spacing: Metrics.lightingSectionSpacing) {
            HStack(spacing: Metrics.effectButtonSpacing) {
                ForEach(KeyReaction.allCases, id: \.self) { style in
                    let isOn = liveReaction(lighting.keyReaction).style == style
                    Button {
                        update { Self.reaction($0, style: style) }
                    } label: {
                        Text(title(style))
                            .font(.system(size: Metrics.effectChoiceFontSize))
                            .lineLimit(1)
                            .minimumScaleFactor(Metrics.effectSegmentMinTextScale)
                            .frame(maxWidth: .infinity,
                                   minHeight: Metrics.effectSegmentButtonHeight)
                    }
                    .buttonStyle(EffectButtonStyle(selected: isOn))
                }
            }
            .disabled(coordinator.store.isReadOnly)

            VStack(alignment: .leading, spacing: Metrics.lightingSectionSpacing) {
                field(String(localized: "Speed")) {
                    MarkedSlider(value: speedBinding(lighting),
                                 range: Timings.KeyRipple.speedMinimum...Timings.KeyRipple.speedMaximum,
                                 step: Timings.KeyRipple.speedStep,
                                 leadingLabel: "slower",
                                 trailingLabel: "faster")
                        .disabled(coordinator.store.isReadOnly)
                }
                field(String(localized: "Width")) {
                    MarkedSlider(value: widthBinding(lighting),
                                 range: Timings.KeyRipple.widthMinimum...Timings.KeyRipple.widthMaximum,
                                 step: Timings.KeyRipple.widthStep,
                                 leadingLabel: "narrow",
                                 trailingLabel: "wide")
                        .disabled(coordinator.store.isReadOnly)
                }
                field(String(localized: "Rings")) {
                    MarkedSlider(value: ringCountBinding(lighting),
                                 range: Double(Timings.KeyRipple.ringCountMinimum)...Double(Timings.KeyRipple.ringCountMaximum),
                                 step: Double(Timings.KeyRipple.ringCountStep),
                                 numberText: "\(liveReaction(lighting.keyReaction).ringCount)")
                        .disabled(coordinator.store.isReadOnly)
                }
            }
        }
    }

    private func field<Content: View>(_ caption: String,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metrics.lightingFieldSpacing) {
            Text(caption)
                .lightingFieldCaption()
            content()
        }
    }

    private func enabledBinding() -> Binding<Bool> {
        Binding(
            get: { coordinator.resolvedProfile?.lighting.activeKeyReaction != nil },
            set: { newValue in
                update { Self.reaction($0, isEnabled: newValue) }
            }
        )
    }

    private func speedBinding(_ lighting: Profile.Lighting) -> Binding<Double> {
        Binding(
            get: { liveReaction(lighting.keyReaction).speed },
            set: { newValue in
                update { Self.reaction($0, speed: newValue) }
            }
        )
    }

    private func widthBinding(_ lighting: Profile.Lighting) -> Binding<Double> {
        Binding(
            get: { liveReaction(lighting.keyReaction).width },
            set: { newValue in
                update { Self.reaction($0, width: newValue) }
            }
        )
    }

    private func ringCountBinding(_ lighting: Profile.Lighting) -> Binding<Double> {
        Binding(
            get: { Double(liveReaction(lighting.keyReaction).ringCount) },
            set: { newValue in
                update { Self.reaction($0, ringCount: newValue) }
            }
        )
    }

    private func liveReaction(_ fallback: KeyReactionSettings) -> KeyReactionSettings {
        coordinator.resolvedProfile?.lighting.keyReaction ?? fallback
    }

    private func update(_ change: (KeyReactionSettings) -> KeyReactionSettings) {
        guard let current = coordinator.resolvedProfile?.lighting.keyReaction else { return }
        let next = change(current)
        guard next != current else { return }
        coordinator.editLighting { $0.keyReaction = next }
    }

    private static func reaction(_ current: KeyReactionSettings,
                                 isEnabled: Bool? = nil,
                                 style: KeyReaction? = nil,
                                 speed: Double? = nil,
                                 width: Double? = nil,
                                 ringCount: Double? = nil) -> KeyReactionSettings {
        KeyReactionSettings(
            isEnabled: isEnabled ?? current.isEnabled,
            style: style ?? current.style,
            speed: speed ?? current.speed,
            width: width ?? current.width,
            ringCount: ringCount.map { Int($0.rounded()) } ?? current.ringCount)
    }

    private func title(_ style: KeyReaction) -> String {
        switch style {
        case .dark: return String(localized: "Dark")
        case .light: return String(localized: "Light")
        case .random: return String(localized: "Colorful")
        }
    }
}
