import SwiftUI

struct SwitchOffCard: View {
    @ObservedObject var coordinator: WindowModel

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.lightingHeaderSpacing) {
            Text(String(localized: "Switch off lighting"))
                .lightingCardTitle()

            Toggle(isOn: fieldBinding(\.offWhenDisplayOff)) {
                Text(String(localized: "When display is turned Off"))
            }
            .toggleStyle(AutoSwitchToggleStyle())
            .disabled(coordinator.store.isReadOnly)

            Toggle(isOn: fieldBinding(\.offWhenIdle)) {
                Text(String(localized: "When idle for (minutes)"))
            }
            .toggleStyle(AutoSwitchToggleStyle())
            .overlay(alignment: .trailing) {
                HStack(spacing: Metrics.autoSwitchGap) {
                    Text(String(localized: "\(coordinator.lightingPolicy.idleMinutes) min"))
                        .font(.system(size: Metrics.lightingValueFontSize).monospacedDigit())
                        .foregroundStyle(Theme.secondaryText)
                        .opacity(coordinator.store.isReadOnly
                                 ? Theme.controlDisabledOpacity : 1)
                        .fixedSize()
                    NumberStepper(value: fieldBinding(\.idleMinutes), range: 1...60)
                }
                .contentShape(Rectangle())
                .onTapGesture {}
                .padding(.trailing, Metrics.toggleWidth + Metrics.autoSwitchGap)
            }
            .disabled(coordinator.store.isReadOnly)
        }
        .lightingCard()
    }

    private func fieldBinding<Value>(_ keyPath: WritableKeyPath<LightingPolicySettings, Value>) -> Binding<Value> {
        Binding(
            get: { coordinator.lightingPolicy[keyPath: keyPath] },
            set: { newValue in
                var settings = coordinator.lightingPolicy
                settings[keyPath: keyPath] = newValue
                coordinator.updateLightingPolicy(settings)
            }
        )
    }
}
