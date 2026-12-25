import SwiftUI

struct BrightnessCard: View {
    @ObservedObject var coordinator: WindowModel

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.lightingHeaderSpacing) {
            if let lighting = coordinator.resolvedProfile?.lighting {
                Toggle(isOn: enabledBinding(lighting)) {
                    Text(String(localized: "Brightness"))
                }
                .toggleStyle(AutoSwitchToggleStyle(
                    fillsWidth: true,
                    labelFont: .system(size: Metrics.lightingCardTitleFontSize,
                                       weight: .semibold),
                    labelColor: Theme.secondaryText))
                .disabled(coordinator.store.isReadOnly)

                MarkedSlider(value: percentBinding(lighting), range: 0...100, step: 1)
                    .disabled(coordinator.store.isReadOnly)
            } else {
                Text(String(localized: "No profile. Nothing to light up."))
                    .lightingNote()
            }
        }
        .lightingCard()
    }

    private func enabledBinding(_ lighting: Profile.Lighting) -> Binding<Bool> {
        Binding(
            get: { lighting.brightnessEnabled },
            set: { newValue in
                coordinator.editLighting { $0.brightnessEnabled = newValue }
            }
        )
    }

    private func percentBinding(_ lighting: Profile.Lighting) -> Binding<Double> {
        Binding(
            get: {
                Double(coordinator.resolvedProfile?.lighting.brightnessPercent
                       ?? lighting.brightnessPercent)
            },
            set: { newValue in
                coordinator.editLighting { $0.brightnessPercent = Int(newValue.rounded()) }
            }
        )
    }
}
