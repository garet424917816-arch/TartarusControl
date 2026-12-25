import SwiftUI

struct KeyPainter: View {
    @ObservedObject var coordinator: WindowModel

    var isFillAllActive: Bool = false

    var onToggleFillAll: () -> Void = {}

    @Environment(\.ink) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.lightingHeaderSpacing) {
            Text(String(localized: "Key painter"))
                .lightingCardTitle()

            if coordinator.resolvedProfile?.lighting != nil {
                HStack(spacing: Metrics.effectButtonSpacing) {
                    fillAllButton
                    Button(String(localized: "Clear")) { clear() }
                        .buttonStyle(PanelButtonStyle(hoverLightens: true))
                        .disabled(coordinator.store.isReadOnly)
                }
            } else {
                Text(String(localized: "No profile. Nothing to light up."))
                    .lightingNote()
            }
        }
        .lightingCard()
    }

    private var fillAllButton: some View {
        Button { onToggleFillAll() } label: {
            Text(String(localized: "Fill All"))
        }
        .buttonStyle(PanelButtonStyle(tone: isFillAllActive ? .accent(ink) : .standard,
                                      hoverLightens: true))
        .disabled(coordinator.store.isReadOnly)
    }

    func fillAll(with rgb: RGB) {
        guard let leds = coordinator.deviceMap?.leds else { return }
        coordinator.editLighting { profile in
            guard case .customFrame(var keyColors) = profile.effect else { return }
            for led in leds {
                keyColors.colors[led.name] = rgb
            }
            profile.effect = .customFrame(keyColors)
        }
    }

    private func clear() {
        coordinator.editLighting { profile in
            guard case .customFrame = profile.effect else { return }
            profile.effect = .customFrame(KeyColors())
        }
    }

    func color(of ledName: String) -> RGB {
        guard let effect = coordinator.resolvedProfile?.lighting.effect,
              case .customFrame(let keyColors) = effect else { return .black }
        return keyColors.colors[ledName] ?? .black
    }

    func paint(_ ledName: String, with rgb: RGB) {
        coordinator.editLighting { profile in
            guard case .customFrame(var keyColors) = profile.effect else { return }
            keyColors.colors[ledName] = rgb
            profile.effect = .customFrame(keyColors)
        }
    }
}
