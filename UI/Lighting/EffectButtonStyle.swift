import SwiftUI

struct EffectButtonStyle: ButtonStyle {
    var selected: Bool
    var isPattern: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        EffectChoiceBody(configuration: configuration, selected: selected,
                         isPattern: isPattern)
    }

    private struct EffectChoiceBody: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        let isPattern: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.ink) private var ink
        @Environment(\.accent) private var accent
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(foreground)
                .background(background)
                .overlay(alignment: .bottom) { underline }
                .contentShape(RoundedRectangle(cornerRadius: Metrics.effectChoiceRadius))
                .onHover { isHovering = $0 }
        }

        private var foreground: Color {
            guard isEnabled else { return Theme.disabledText }
            if selected || isHovering { return .white }
            return Theme.effectChoiceText
        }

        @ViewBuilder
        private var background: some View {
            if selected {
                selectedBackground
            } else {
                RoundedRectangle(cornerRadius: Metrics.effectChoiceRadius)
                    .fill(isEnabled && isHovering
                          ? Theme.effectChoiceHover
                          : Theme.effectChoiceBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: Metrics.effectChoiceRadius)
                            .strokeBorder(
                                Color.white.opacity(Theme.effectChoiceOutlineOpacity),
                                lineWidth: Metrics.effectChoiceOutlineWidth)
                    )
            }
        }

        private var selectedBackground: some View {
            RoundedRectangle(cornerRadius: Metrics.effectChoiceRadius)
                .fill(LinearGradient(colors: [Theme.effectChoiceSelectedTop,
                                              Theme.effectChoiceSelectedBottom],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.effectChoiceRadius)
                        .fill(LinearGradient(
                            colors: [
                                ink.opacity(Theme.effectChoiceSelectedInkTopOpacity),
                                ink.opacity(Theme.effectChoiceSelectedInkBottomOpacity)
                            ],
                            startPoint: .top, endPoint: .bottom))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.effectChoiceRadius)
                        .strokeBorder(
                            ink.opacity(Theme.effectChoiceSelectedOutlineOpacity),
                            lineWidth: Metrics.effectChoiceOutlineWidth)
                )
                .shadow(color: isEnabled
                        ? accent.opacity(Theme.effectChoiceGlowOpacity) : .clear,
                        radius: Metrics.effectChoiceGlowRadius)
        }

        @ViewBuilder
        private var underline: some View {
            if selected && !isPattern {
                RoundedRectangle(cornerRadius: Metrics.effectChoiceUnderlineRadius)
                    .fill(ink)
                    .frame(width: Metrics.effectChoiceUnderlineWidth,
                           height: Metrics.effectChoiceUnderlineHeight)
                    .shadow(color: isEnabled ? accent : .clear,
                            radius: Metrics.effectChoiceUnderlineGlowRadius)
                    .padding(.bottom, Metrics.effectChoiceUnderlineInset)
            }
        }
    }
}
