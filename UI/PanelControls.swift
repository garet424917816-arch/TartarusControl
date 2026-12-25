import SwiftUI

struct DropdownField<Label: View, Content: View>: View {
    var height: CGFloat
    @ViewBuilder var label: () -> Label
    @ViewBuilder var content: () -> Content
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 0) {
                label()
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: Metrics.fieldArrowSpacing)
                Image(systemName: "chevron.down")
                    .font(.system(size: Metrics.fieldArrowSize, weight: .semibold))
                    .foregroundStyle(Theme.fieldArrow)
            }
            .font(.system(size: Metrics.fieldFontSize))
            .foregroundStyle(Theme.primaryText)
            .padding(.leading, Metrics.fieldPaddingLeading)
            .padding(.trailing, Metrics.fieldPaddingTrailing)
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: Theme.smallRadius)
                    .fill(Theme.fieldBackground)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(Theme.fieldHighlight)
                            .frame(height: Metrics.fieldHighlightHeight)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.smallRadius))
            )
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : Theme.controlDisabledOpacity)
        }
        .menuStyle(.button)
        .buttonStyle(MenuLabelButtonStyle())
        .menuIndicator(.hidden)
        .labelStyle(.titleAndIcon)
    }
}

private struct MenuLabelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

struct MenuChoice<Label: View>: View {
    let isSelected: Bool
    let action: () -> Void
    private let label: Label

    init(isSelected: Bool, action: @escaping () -> Void,
         @ViewBuilder label: () -> Label) {
        self.isSelected = isSelected
        self.action = action
        self.label = label()
    }

    var body: some View {
        Toggle(isOn: Binding(get: { isSelected }, set: { isOn in
            if isOn && !isSelected { action() }
        })) {
            label
        }
    }
}

extension MenuChoice where Label == Text {
    init(_ title: String, isSelected: Bool, action: @escaping () -> Void) {
        self.init(isSelected: isSelected, action: action) { Text(title) }
    }
}

struct InkTintedBackground: View {
    let ink: Color
    let tint: Double
    var radius: CGFloat = Theme.smallRadius
    var outline: Color
    var outlineWidth: CGFloat = 1

    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(Theme.cardButtonBackground)
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .fill(ink.opacity(tint))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(outline, lineWidth: outlineWidth)
            )
    }
}

struct PanelButtonStyle: ButtonStyle {
    enum Tone {
        case standard
        case accent(Color)
        case record(ink: Color, accent: Color, recording: Bool)
    }

    var height: CGFloat = Metrics.buttonHeight
    var radius: CGFloat = Theme.smallRadius
    var paddingH: CGFloat = Metrics.buttonPaddingH
    var weight: Font.Weight = .regular
    var tone: Tone = .standard
    var dimsWhenPressed = true
    var hoverLightens = false

    func makeBody(configuration: Configuration) -> some View {
        PanelButtonBody(configuration: configuration, height: height,
                        radius: radius, paddingH: paddingH,
                        weight: weight, tone: tone,
                        dimsWhenPressed: dimsWhenPressed,
                        hoverLightens: hoverLightens)
    }

    private struct PanelButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let height: CGFloat
        let radius: CGFloat
        let paddingH: CGFloat
        let weight: Font.Weight
        let tone: Tone
        let dimsWhenPressed: Bool
        let hoverLightens: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .font(.system(size: Metrics.buttonFontSize, weight: weight))
                .foregroundStyle(foreground)
                .padding(.horizontal, paddingH)
                .frame(height: height)
                .background(background)
                .contentShape(RoundedRectangle(cornerRadius: radius))
                .opacity(dimsWhenPressed && configuration.isPressed ? Metrics.buttonPressedOpacity : 1)
                .onHover { isHovering = $0 }
        }

        private var hoverHighlighted: Bool {
            hoverLightens && isEnabled && isHovering
        }

        private var foreground: Color {
            guard isEnabled else { return Theme.disabledText }
            switch tone {
            case .standard:
                return Theme.primaryText
            case .accent:
                return .white
            case .record(_, _, let recording):
                return recording ? .white : Theme.primaryText
            }
        }

        @ViewBuilder
        private var background: some View {
            switch tone {
            case .standard:
                standardBackground
            case .accent(let ink):
                if isEnabled {
                    InkTintedBackground(ink: ink, tint: Metrics.inkTintEnabled,
                                        radius: radius, outline: ink)
                        .overlay(
                            RoundedRectangle(cornerRadius: radius)
                                .fill(hoverHighlighted
                                      ? Theme.panelButtonHoverHighlight : Color.clear)
                        )
                } else {
                    standardBackground
                }
            case .record(let ink, let accent, let recording):
                InkTintedBackground(
                    ink: ink,
                    tint: recording ? Metrics.inkTintRecordActive : Metrics.inkTintRecordIdle,
                    radius: radius,
                    outline: recording
                        ? ink
                        : ink.opacity(Metrics.inkOutlineRecordIdle),
                    outlineWidth: recording
                        ? Metrics.recordOutlineWidth : Metrics.buttonOutlineWidth)
                    .shadow(color: recording
                            ? accent.opacity(Metrics.recordGlowOpacity) : .clear,
                            radius: recording ? Metrics.recordGlowRadius : 0)
            }
        }

        private var standardBackground: some View {
            RoundedRectangle(cornerRadius: radius)
                .fill(hoverHighlighted ? Theme.panelButtonHover : Theme.cardButtonBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: radius)
                        .strokeBorder(Theme.controlOutline,
                                      lineWidth: Metrics.buttonOutlineWidth)
                )
        }
    }
}

struct AutoSwitchToggleStyle: ToggleStyle {
    let ink: Color?
    let accent: Color?
    var fontSize: CGFloat = Metrics.autoSwitchFontSize
    var labelFont: Font? = nil
    var labelColor: Color = Theme.secondaryText
    var fillsWidth = false
    var dimsWhenDisabled = false

    init(ink: Color, accent: Color) {
        self.ink = ink
        self.accent = accent
    }

    init(fillsWidth: Bool = true,
         fontSize: CGFloat = Metrics.lightingSwitchFontSize,
         labelFont: Font? = nil,
         labelColor: Color = Theme.primaryText,
         dimsWhenDisabled: Bool = true) {
        self.ink = nil
        self.accent = nil
        self.fillsWidth = fillsWidth
        self.fontSize = fontSize
        self.labelFont = labelFont
        self.labelColor = labelColor
        self.dimsWhenDisabled = dimsWhenDisabled
    }

    func makeBody(configuration: Configuration) -> some View {
        AutoSwitchBody(configuration: configuration, ink: ink, accent: accent,
                       fontSize: fontSize, labelFont: labelFont,
                       labelColor: labelColor, fillsWidth: fillsWidth,
                       dimsWhenDisabled: dimsWhenDisabled)
    }

    private struct AutoSwitchBody: View {
        let configuration: ToggleStyleConfiguration
        let ink: Color?
        let accent: Color?
        let fontSize: CGFloat
        let labelFont: Font?
        let labelColor: Color
        let fillsWidth: Bool
        let dimsWhenDisabled: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.ink) private var environmentInk
        @Environment(\.accent) private var environmentAccent

        private var resolvedInk: Color { ink ?? environmentInk }
        private var resolvedAccent: Color { accent ?? environmentAccent }
        private var disabledDim: Double {
            dimsWhenDisabled && !isEnabled ? Theme.controlDisabledOpacity : 1
        }

        var body: some View {
            Button {
                configuration.isOn.toggle()
            } label: {
                HStack(spacing: Metrics.autoSwitchGap) {
                    configuration.label
                        .font(labelFont ?? .system(size: fontSize))
                        .foregroundStyle(labelColor)
                        .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
                    track
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(disabledDim)
            .disabled(!isEnabled)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
            }
        }

        private var track: some View {
            let isOn = configuration.isOn
            let glows = isOn && !(dimsWhenDisabled && !isEnabled)
            let trackInk = resolvedInk
            let trackAccent = resolvedAccent
            return ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Metrics.toggleRadius)
                    .fill(Theme.toggleTrack)
                    .overlay(
                        RoundedRectangle(cornerRadius: Metrics.toggleRadius)
                            .strokeBorder(
                                isOn ? trackInk.opacity(Metrics.toggleEnabledOutlineOpacity)
                                    : Theme.toggleTrackOutline,
                                lineWidth: Metrics.toggleOutlineWidth)
                    )
                    .shadow(color: glows
                            ? trackAccent.opacity(Metrics.toggleGlowOpacity) : .clear,
                            radius: Metrics.toggleGlowRadius)
                thumb(isOn: isOn, ink: trackInk)
                    .offset(x: Metrics.toggleThumbInset
                            + (isOn ? Metrics.toggleThumbTravel : 0))
            }
            .frame(width: Metrics.toggleWidth, height: Metrics.toggleHeight)
            .animation(.easeOut(duration: Theme.transition), value: isOn)
        }

        private func thumb(isOn: Bool, ink: Color) -> some View {
            RoundedRectangle(cornerRadius: Metrics.toggleThumbRadius)
                .fill(LinearGradient(colors: [Theme.toggleThumbTop,
                                              Theme.toggleThumbBottom],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(
                    Rectangle()
                        .fill(isOn ? ink : Theme.toggleMarkOff)
                        .frame(width: Metrics.toggleMarkWidth,
                               height: Metrics.toggleMarkHeight)
                )
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Color.white.opacity(Metrics.toggleThumbHighlightOpacity))
                        .frame(height: Metrics.toggleHighlightHeight)
                }
                .frame(width: Metrics.toggleThumbWidth,
                       height: Metrics.toggleThumbHeight)
                .clipShape(RoundedRectangle(cornerRadius: Metrics.toggleThumbRadius))
                .shadow(color: Color.black.opacity(Metrics.toggleThumbShadowOpacity),
                        radius: Metrics.toggleThumbShadowRadius,
                        y: Metrics.toggleThumbShadowOffset)
        }
    }
}

struct KeycapView: View {
    enum Size: Equatable {
        case editor
        case step
    }

    let text: String
    var size: Size = .editor

    private var isWide: Bool { size == .editor && text.count > 1 }

    private var minWidth: CGFloat {
        size == .editor ? Metrics.keycapMinSize : Metrics.keycapStepMinWidth
    }

    private var minHeight: CGFloat {
        size == .editor ? Metrics.keycapMinSize : Metrics.keycapStepHeight
    }

    private var paddingH: CGFloat {
        size == .editor ? Metrics.keycapPaddingH : Metrics.keycapStepPaddingH
    }

    private var radius: CGFloat {
        size == .editor ? Metrics.keycapRadius : Metrics.keycapStepRadius
    }

    private var fontSize: CGFloat {
        switch size {
        case .editor: return isWide ? Metrics.keycapWideFontSize : Metrics.keycapFontSize
        case .step: return Metrics.keycapStepFontSize
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, paddingH)
            .frame(minWidth: minWidth, minHeight: minHeight)
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(LinearGradient(colors: [Theme.keycapTop, Theme.keycapBottom],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(Theme.keycapHighlight)
                            .frame(height: Metrics.keycapHighlightHeight)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: radius))
                    .overlay(
                        RoundedRectangle(cornerRadius: radius)
                            .strokeBorder(Theme.keycapOutline,
                                          lineWidth: Metrics.keycapOutlineWidth)
                    )
                    .shadow(color: Theme.keycapShadow, radius: 0,
                            y: Metrics.keycapShadowOffset)
            )
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y),
                          proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct NumberFieldModifier: ViewModifier {
    let ink: Color
    var isFocused = false
    var height: CGFloat = Metrics.numberFieldHeight
    var radius: CGFloat = Metrics.numberFieldRadius
    var paddingLeading: CGFloat = Metrics.numberFieldPaddingH
    var paddingTrailing: CGFloat = Metrics.numberFieldPaddingH
    var font: Font = .system(size: Metrics.numberFieldFontSize).monospacedDigit()
    var dimsWhenDisabled = true
    let activate: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(font)
            .foregroundStyle(Theme.primaryText)
            .padding(.leading, paddingLeading)
            .padding(.trailing, paddingTrailing)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(Theme.fieldBackground)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(Theme.numberFieldHighlight)
                            .frame(height: Metrics.fieldHighlightHeight)
                            .clipShape(RoundedRectangle(cornerRadius: radius))
                    }
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(ink,
                                  lineWidth: isFocused
                                    ? Metrics.numberFieldFocusOutlineWidth : 0)
            )
            .opacity(dimsWhenDisabled && !isEnabled
                     ? Theme.controlDisabledOpacity : 1)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded {
                if isEnabled { activate() }
            })
    }
}

extension View {
    func numberField(ink: Color, isFocused: Bool = false,
                     height: CGFloat = Metrics.numberFieldHeight,
                     font: Font = .system(size: Metrics.numberFieldFontSize).monospacedDigit(),
                     radius: CGFloat = Metrics.numberFieldRadius,
                     paddingLeading: CGFloat = Metrics.numberFieldPaddingH,
                     paddingTrailing: CGFloat = Metrics.numberFieldPaddingH,
                     dimsWhenDisabled: Bool = true,
                     activate: @escaping () -> Void) -> some View {
        modifier(NumberFieldModifier(ink: ink, isFocused: isFocused,
                                     height: height, radius: radius,
                                     paddingLeading: paddingLeading,
                                     paddingTrailing: paddingTrailing,
                                     font: font,
                                     dimsWhenDisabled: dimsWhenDisabled,
                                     activate: activate))
    }
}

struct NumberField: View {
    @Binding var value: Int
    let ink: Color
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("", value: $value, format: .number)
            .numberField(ink: ink, isFocused: isFocused) { isFocused = true }
            .focused($isFocused)
    }
}

struct NumberStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(spacing: 0) {
            stepButton(up: true)
            stepButton(up: false)
        }
        .frame(width: Metrics.numberStepperWidth,
               height: Metrics.numberStepperHeight)
        .background(
            RoundedRectangle(cornerRadius: Metrics.numberStepperRadius)
                .fill(Theme.cardButtonBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.numberStepperRadius)
                .strokeBorder(Theme.controlOutline,
                              lineWidth: Metrics.buttonOutlineWidth)
        )
        .clipShape(RoundedRectangle(cornerRadius: Metrics.numberStepperRadius))
        .opacity(isEnabled ? 1 : Theme.controlDisabledOpacity)
        .accessibilityRepresentation {
            Stepper(value: $value, in: range) { EmptyView() }
                .disabled(!isEnabled)
        }
    }

    private func stepButton(up: Bool) -> some View {
        Button {
            step(up ? 1 : -1)
        } label: {
            Image(systemName: up ? "chevron.up" : "chevron.down")
                .font(.system(size: Metrics.numberStepperArrowFontSize, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(StepperHalfStyle())
        .buttonRepeatBehavior(.enabled)
    }

    private func step(_ delta: Int) {
        guard isEnabled else { return }
        let current = value
        let next = min(max(current + delta, range.lowerBound), range.upperBound)
        guard next != current else { return }
        value = next
    }

    private struct StepperHalfStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            StepperHalfBody(configuration: configuration)
        }
    }

    private struct StepperHalfBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .background(
                    Rectangle()
                        .fill(isEnabled && isHovering
                              ? Theme.stepperHover : Color.clear)
                )
                .opacity(configuration.isPressed ? Metrics.buttonPressedOpacity : 1)
                .onHover { isHovering = $0 }
        }
    }
}
