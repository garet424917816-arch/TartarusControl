import SwiftUI

struct EffectPicker: View {
    @ObservedObject var coordinator: WindowModel

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.lightingHeaderSpacing) {
            Text(String(localized: "Quick Effects"))
                .lightingCardTitle()

            if let lighting = coordinator.resolvedProfile?.lighting {
                let current = EffectKind(current: lighting.effect)
                LazyVGrid(columns: Self.gridColumns,
                          spacing: Metrics.effectButtonSpacing) {
                    ForEach(EffectKind.allCases) { kind in
                        row(kind, current: current)
                    }
                }
            } else {
                Text(String(localized: "No profile. Nothing to light up."))
                    .lightingNote()
            }
        }
        .lightingCard()
    }

    private static let gridColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: Metrics.effectButtonSpacing),
        count: Metrics.effectGridColumnCount)

    private func row(_ kind: EffectKind, current: EffectKind) -> some View {
        let selected = kind == current

        return Button {
            if kind == .off {
                toggleOff()
            } else {
                coordinator.editLighting { profile in
                    profile.effect = effect(kind, carrying: profile)
                }
            }
        } label: {
            Text(kind.title)
                .font(.system(size: Metrics.effectGridFontSize))
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(Metrics.effectSegmentMinTextScale)
                .padding(.horizontal, Metrics.effectChoicePaddingH)
                .frame(maxWidth: .infinity, minHeight: Metrics.effectChoiceHeight)
        }
        .buttonStyle(EffectButtonStyle(selected: selected))
        .disabled(coordinator.store.isReadOnly)
    }

    private func toggleOff() {
        guard let profile = coordinator.resolvedProfile else { return }

        if case .off = profile.lighting.effect {
            guard let remembered = coordinator.lightingMemory.off(profile.id) else { return }
            let kind = EffectKind(current: remembered)
            coordinator.editLighting { lighting in
                lighting.effect = kind == .custom
                    ? effect(.custom, carrying: lighting)
                    : remembered
            }
        } else {
            let previous = profile.lighting.effect
            coordinator.editLighting { lighting in
                lighting.effect = effect(.off, carrying: lighting)
            }
            coordinator.rememberEffectBeforeOff(previous, profileID: profile.id)
        }
    }

    private func effect(_ kind: EffectKind, carrying current: Profile.Lighting) -> Profile.Lighting.Effect {
        let profileID = coordinator.resolvedProfile?.id

        if kind != .custom, case .customFrame(let colors) = current.effect,
           let profileID {
            coordinator.rememberKeyPaint(colors, profileID: profileID)
        }

        if let profileID {
            coordinator.rememberEffectParams(current.effect, profileID: profileID)
        }

        if let profileID,
           let resolved = coordinator.lightingMemory.params.resolve(kind.sample,
                                                                     current: current.effect,
                                                                     profileID: profileID) {
            return resolved
        }

        switch kind {
        case .off:
            return .off
        case .staticColor:
            return .staticColor(current.displayColor)
        case .breathing:
            return .breathing(.one(current.displayColor))
        case .spectrumCycling:
            return .spectrum
        case .wave:
            return .wave(direction: .right, speed: Profile.Lighting.defaultSpeed)
        case .reactive:
            return .reactive(color: current.displayColor, duration: .medium)
        case .wheel:
            return .wheel(.default)
        case .starlight:
            return .starlight(colors: .one(current.displayColor), duration: .medium)
        case .fire:
            return .fire(.default)
        case .tidal:
            let base = TidalSettings.default
            return .tidal(TidalSettings(speed: base.speed,
                                        colors: .one(current.displayColor),
                                        inward: base.inward,
                                        center: base.center))
        case .wave2:
            return .wave2(.default)
        case .custom:
            if case .customFrame = current.effect {
                return current.effect
            }
            if let profileID = coordinator.resolvedProfile?.id,
               let remembered = coordinator.lightingMemory.paint(profileID) {
                return .customFrame(KeyPaintMemory.filtered(remembered,
                                                            leds: coordinator.deviceMap?.leds ?? []))
            }
            var colors = KeyColors()
            if let leds = coordinator.deviceMap?.leds {
                for led in leds {
                    colors.colors[led.name] = current.displayColor
                }
            }
            return .customFrame(colors)
        }
    }
}

enum EffectKind: CaseIterable, Identifiable, Equatable {
    case off
    case breathing
    case fire
    case reactive
    case wheel
    case spectrumCycling
    case starlight
    case staticColor
    case tidal
    case wave
    case wave2
    case custom

    var id: Self { self }

    var sample: Profile.Lighting.Effect {
        switch self {
        case .off: return .off
        case .breathing: return .breathing(.random)
        case .fire: return .fire(.default)
        case .reactive: return .reactive(color: RGB.black, duration: .mediumShort)
        case .wheel: return .wheel(.default)
        case .spectrumCycling: return .spectrum
        case .starlight: return .starlight(colors: .random, duration: .medium)
        case .staticColor: return .staticColor(RGB.black)
        case .tidal: return .tidal(.default)
        case .wave: return .wave(direction: .right, speed: Profile.Lighting.defaultSpeed)
        case .wave2: return .wave2(.default)
        case .custom: return .customFrame(KeyColors())
        }
    }

    var title: String {
        sample.localizedTitle
    }

    init(current effect: Profile.Lighting.Effect) {
        switch effect {
        case .off: self = .off
        case .staticColor: self = .staticColor
        case .breathing: self = .breathing
        case .spectrum: self = .spectrumCycling
        case .wave: self = .wave
        case .reactive: self = .reactive
        case .starlight: self = .starlight
        case .fire: self = .fire
        case .wheel: self = .wheel
        case .tidal: self = .tidal
        case .wave2: self = .wave2
        case .customFrame: self = .custom
        }
    }
}

