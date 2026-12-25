import SwiftUI

struct MarkedSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>

    var step: Double? = nil

    var leadingLabel: LocalizedStringKey? = nil
    var trailingLabel: LocalizedStringKey? = nil

    var numberField: Binding<Int>? = nil

    var numberText: String? = nil

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.ink) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.sliderLabelSpacing) {
            HStack(spacing: Metrics.sliderValueSpacing) {
                SliderBar(value: $value, range: range, step: step, ink: ink)
                percentValue
                if let numberField {
                    NumberField(value: numberField, ink: ink)
                        .frame(width: Metrics.sliderNumberFieldWidth)
                }
            }
            if hasDirectionLabels {
                directionLabels
                    .padding(.trailing, labelsTrailing)
            }
        }
    }

    private var directionLabels: some View {
        HStack(spacing: 0) {
            if let leadingLabel { caption(leadingLabel) }
            Spacer(minLength: Metrics.sliderLabelMinGap)
            if let trailingLabel { caption(trailingLabel) }
        }
    }

    private var hasDirectionLabels: Bool {
        leadingLabel != nil || trailingLabel != nil
    }

    private var labelsTrailing: CGFloat {
        var trailing = Metrics.sliderValueSpacing + Metrics.sliderValueWidth
        if numberField != nil {
            trailing += Metrics.sliderValueSpacing + Metrics.sliderNumberFieldWidth
        }
        return trailing
    }

    private var percentValue: some View {
        Text(numberText ?? String(localized: "\(percent)%"))
            .font(.system(size: Metrics.sliderValueFontSize).monospacedDigit())
            .foregroundStyle(Theme.secondaryText)
            .frame(width: Metrics.sliderValueWidth, alignment: .trailing)
            .opacity(isEnabled ? 1 : Theme.controlDisabledOpacity)
    }

    private var percent: Int {
        Int((SliderScale.fraction(value, in: range) * 100).rounded())
    }

    private func caption(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.system(size: Metrics.sliderLabelFontSize))
            .foregroundStyle(Theme.mutedText)
            .lineLimit(1)
            .opacity(isEnabled ? 1 : Theme.controlDisabledOpacity)
    }
}

struct SliderBar: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    var kind: SliderTrack.Kind = .field
    var showsTicks = true
    var dimsWhenDisabled = true
    let ink: Color

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        GeometryReader { geometry in
            SliderTrack(fraction: SliderScale.fraction(value, in: range),
                        kind: kind, ink: ink, showsTicks: showsTicks)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { event in
                            guard isEnabled else { return }
                            setValue(atX: Double(event.location.x),
                                     width: Double(geometry.size.width))
                        }
                )
        }
        .frame(height: Metrics.sliderTrackHeight)
        .opacity(dimsWhenDisabled && !isEnabled
                 ? Theme.controlDisabledOpacity : 1)
        .focusable(interactions: .activate)
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
            guard isEnabled else { return .ignored }
            adjust(by: press.key == .leftArrow ? -1 : 1)
            return .handled
        }
        .accessibilityRepresentation {
            if let step {
                Slider(value: $value, in: range, step: step)
            } else {
                Slider(value: $value, in: range)
            }
        }
    }

    private func setValue(atX x: Double, width: Double) {
        let next = SliderScale.value(atX: x, width: width, in: range, step: step)
        set(next)
    }

    private func adjust(by direction: Double) {
        let delta = step ?? (range.upperBound - range.lowerBound)
            * Metrics.sliderArrowStepFraction
        guard delta > 0 else { return }
        set(value + direction * delta)
    }

    private func set(_ next: Double) {
        let clamped = min(max(next, range.lowerBound), range.upperBound)
        guard clamped != value else { return }
        value = clamped
    }
}

struct SliderTrack: View {
    enum Kind {
        case field
        case brightness(Color)
    }

    let fraction: Double
    let kind: Kind
    let ink: Color
    var showsTicks = true

    private static let divisions = 10
    private static let majorDivision = divisions / 2

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let clamped = CGFloat(min(max(fraction, 0), 1))
            let halfHandle = Metrics.sliderHandleWidth / 2
            let handleX = min(max(width * clamped, halfHandle),
                              max(width - halfHandle, halfHandle))
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    trackBackground
                    if case .field = kind {
                        Rectangle()
                            .fill(ink.opacity(Theme.sliderFillOpacity))
                            .frame(width: width * clamped, height: height)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Metrics.sliderTrackRadius))
                if showsTicks {
                    ticks(width: width, height: height)
                }
                handle(height: height)
                    .position(x: handleX, y: height / 2)
            }
            .frame(width: width, height: height, alignment: .topLeading)
        }
        .frame(height: Metrics.sliderTrackHeight)
    }

    @ViewBuilder
    private var trackBackground: some View {
        switch kind {
        case .field:
            RoundedRectangle(cornerRadius: Metrics.sliderTrackRadius)
                .fill(Theme.fieldBackground)
        case .brightness(let color):
            RoundedRectangle(cornerRadius: Metrics.sliderTrackRadius)
                .fill(LinearGradient(colors: [Theme.sliderBrightTrackStart, color],
                                     startPoint: .leading, endPoint: .trailing))
        }
    }

    private func ticks(width: CGFloat, height: CGFloat) -> some View {
        ForEach(1..<Self.divisions, id: \.self) { division in
            let isMajor = division == Self.majorDivision
            let tickHeight = isMajor ? Metrics.sliderTickMajorHeight
                                     : Metrics.sliderTickMinorHeight
            Rectangle()
                .fill(isMajor ? Theme.sliderTickMajor : Theme.sliderTickMinor)
                .frame(width: Metrics.sliderTickWidth, height: tickHeight)
                .position(x: width * CGFloat(division) / CGFloat(Self.divisions),
                          y: height - tickHeight / 2)
                .allowsHitTesting(false)
        }
    }

    private func handle(height: CGFloat) -> some View {
        let isBrightness: Bool
        if case .brightness = kind { isBrightness = true } else { isBrightness = false }
        return RoundedRectangle(cornerRadius: Metrics.sliderHandleRadius)
            .fill(isBrightness ? Theme.sliderBrightHandle : ink)
            .frame(width: Metrics.sliderHandleWidth, height: height)
            .background {
                if isBrightness {
                    RoundedRectangle(
                        cornerRadius: Metrics.sliderHandleRadius
                            + Metrics.sliderHandleOutlineWidth)
                        .fill(Theme.sliderBrightHandleOutline)
                        .padding(-Metrics.sliderHandleOutlineWidth)
                }
            }
    }
}
