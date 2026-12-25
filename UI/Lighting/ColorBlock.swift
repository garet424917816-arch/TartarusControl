import SwiftUI

enum LightingColorField: Equatable, Sendable {
    case primary
    case secondary
    case fireCold
    case fireHot
    case tidalFirst
    case tidalSecond

    var label: String {
        switch self {
        case .primary: return String(localized: "Color 1")
        case .secondary: return String(localized: "Color 2")
        case .fireCold: return String(localized: "Fire cold")
        case .fireHot: return String(localized: "Fire hot")
        case .tidalFirst: return String(localized: "Tidal first")
        case .tidalSecond: return String(localized: "Tidal second")
        }
    }
}

enum LightingTarget: Equatable, Sendable {
    case key(String)
    case color(LightingColorField)
    case stop(Int)
    case allKeys

    var label: String {
        switch self {
        case .key(let name):
            return String(format: String(localized: "Key %@"), name)
        case .color(let field):
            return field.label
        case .allKeys:
            return String(localized: "All keys")
        case .stop(let index):
            return String(format: String(localized: "Gradient point %lld"), Int64(index + 1))
        }
    }
}

struct ColorSwatchButton: View {
    let color: Color
    let isSelected: Bool
    let isDisabled: Bool
    let onSelect: () -> Void

    @Environment(\.ink) private var ink

    var body: some View {
        Button(action: onSelect) {
            RoundedRectangle(cornerRadius: Metrics.colorSwatchRadius)
                .fill(color)
                .frame(width: Metrics.colorSwatchWidth, height: Metrics.colorSwatchHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.colorSwatchRadius)
                        .strokeBorder(isSelected
                                      ? Theme.colorSwatchSelectedInner
                                      : Theme.colorSwatchOutline,
                                      lineWidth: Metrics.colorSwatchOutlineWidth)
                )
                .overlay {
                    if isSelected { selectedRing }
                }
                .opacity(isDisabled ? Theme.colorChipDisabledOpacity : 1)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }

    private var selectedRing: some View {
        let inset = Metrics.colorSwatchSelectedGap + Metrics.colorSwatchSelectedRingWidth
        return RoundedRectangle(cornerRadius: Metrics.colorSwatchRadius + inset)
            .strokeBorder(ink, lineWidth: Metrics.colorSwatchSelectedRingWidth)
            .padding(-inset)
    }
}

struct ColorBlockView: View {
    @Binding var color: HSVColor

    let target: LightingTarget?
    let isActiveWithoutTarget: Bool
    let hint: String

    let isReadOnly: Bool
    let savedColors: SavedColors

    let onChange: (RGB) -> Void
    let onAddSaved: (RGB) -> Void
    let onRemoveSaved: (Int) -> Void

    @Environment(\.ink) private var ink

    @State private var hexText = ""
    @State private var redText = ""
    @State private var greenText = ""
    @State private var blueText = ""

    private enum Field: Hashable {
        case hex, red, green, blue
    }

    @FocusState private var focusedField: Field?

    @State private var focusedTarget: LightingTarget?

    private var isEnabled: Bool {
        !isReadOnly && (target != nil || isActiveWithoutTarget)
    }

    private var isDimmedByTarget: Bool {
        target == nil && !isActiveWithoutTarget
    }

    private var controlsOpacity: Double {
        if isDimmedByTarget { return Theme.colorBlockMutedOpacity }
        if !isEnabled { return Theme.controlDisabledOpacity }
        return 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.colorBlockSpacing) {
            Text(String(localized: "Color"))
                .lightingCardTitle()

            Text(target.map { String(format: String(localized: "Color: %@"), $0.label) } ?? hint)
                .font(.system(size: Metrics.colorTargetFontSize))
                .foregroundStyle(target == nil ? Theme.secondaryText : Theme.primaryText)
                .fixedSize(horizontal: false, vertical: true)

            hueSaturationField
                .disabled(!isEnabled)
                .opacity(controlsOpacity)

            HStack(spacing: Metrics.colorFieldGap) {
                RoundedRectangle(cornerRadius: Metrics.colorSwatchRadius)
                    .fill(solidColor(color.rgb))
                    .frame(width: Metrics.colorSwatchWidth, height: Metrics.colorSwatchHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: Metrics.colorSwatchRadius)
                            .strokeBorder(Theme.colorSwatchOutline,
                                          lineWidth: Metrics.colorSwatchOutlineWidth)
                    )
                SliderBar(value: brightnessBinding, range: 0...1,
                          kind: .brightness(hueColor), showsTicks: false,
                          dimsWhenDisabled: false, ink: ink)
                Text(String(localized: "\(percent)%"))
                    .font(.system(size: Metrics.sliderValueFontSize).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: Metrics.sliderValueWidth, alignment: .trailing)
            }
            .disabled(!isEnabled)
            .opacity(controlsOpacity)

            HStack(spacing: Metrics.colorFieldGap) {
                valueField("HEX", text: $hexText, field: .hex)
                    .frame(width: Metrics.colorHexFieldWidth)
                valueField("R", text: $redText, field: .red)
                    .frame(maxWidth: .infinity)
                valueField("G", text: $greenText, field: .green)
                    .frame(maxWidth: .infinity)
                valueField("B", text: $blueText, field: .blue)
                    .frame(maxWidth: .infinity)
            }
            .disabled(!isEnabled)
            .opacity(controlsOpacity)

            Rectangle()
                .fill(Theme.colorBlockDivider)
                .frame(height: Metrics.colorDividerHeight)
                .opacity(controlsOpacity)

            HStack(spacing: Metrics.colorChipSpacing) {
                ForEach(Array(RGB.pickerPresets.enumerated()), id: \.offset) { _, preset in
                    chip(preset, onSelect: { apply(preset) })
                }
            }
            .disabled(!isEnabled)
            .opacity(controlsOpacity)

            HStack(spacing: Metrics.colorChipSpacing) {
                ForEach(Array(savedColors.colors.enumerated()), id: \.offset) { index, saved in
                    chip(saved, hoverEnabled: isEnabled, onSelect: { if isEnabled { apply(saved) } })
                        .disabled(isReadOnly)
                        .contextMenu {
                            if !isReadOnly {
                                Button(String(localized: "Delete")) { onRemoveSaved(index) }
                            }
                        }
                }
                if savedColors.colors.count < SavedColors.limit && !isReadOnly {
                    addButton
                        .disabled(!isEnabled)
                }
            }
            .opacity(controlsOpacity)
        }
        .lightingCard()
        .onAppear { syncFields() }
        .onChange(of: color) { _, _ in syncFields() }
        .onChange(of: focusedField) { previous, current in
            if let previous, previous != current {
                commitFocusLoss(previous)
            }
            if current != nil {
                focusedTarget = target
            }
        }
        .onChange(of: target) { _, _ in discardDraftFields() }
    }

    private var hueSaturationField: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let height = max(geo.size.height, 1)
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: Self.hueSpectrum,
                               startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [Theme.colorFieldWhiteClear, Theme.colorFieldWhite],
                               startPoint: .top, endPoint: .bottom)
                Circle()
                    .fill(solidColor(color.rgb))
                    .frame(width: Metrics.colorMarkerDiameter,
                           height: Metrics.colorMarkerDiameter)
                    .overlay(
                        Circle().stroke(Theme.colorMarkerRing,
                                        lineWidth: Metrics.colorMarkerRingWidth)
                    )
                    .shadow(radius: Metrics.colorMarkerShadowRadius)
                    .position(x: min(max(color.hue, 0), 1) * width,
                              y: (1 - min(max(color.saturation, 0), 1)) * height)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.smallRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.smallRadius)
                    .strokeBorder(Theme.colorFieldOutline,
                                  lineWidth: Metrics.colorSwatchOutlineWidth)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard isEnabled else { return }
                        setColor(HSVColor(hue: Double(value.location.x / width),
                                          saturation: Double(1 - value.location.y / height),
                                          value: color.value))
                    }
            )
        }
        .aspectRatio(Metrics.colorFieldWidth / Metrics.colorFieldHeight, contentMode: .fit)
    }

    private static let hueSpectrum: [Color] = (0...6).map {
        Color(hue: Double($0) / 6, saturation: 1, brightness: 1)
    }

    private var brightnessBinding: Binding<Double> {
        Binding(
            get: { Double(min(max(color.value, 0), 1)) },
            set: { newValue in
                setColor(HSVColor(hue: color.hue,
                                  saturation: color.saturation,
                                  value: newValue))
            }
        )
    }

    private var hueColor: Color {
        Color(hue: color.hue, saturation: color.saturation, brightness: 1)
    }

    private var percent: Int {
        Int((SliderScale.fraction(color.value, in: 0...1) * 100).rounded())
    }

    private func valueField(_ caption: String, text: Binding<String>,
                            field: Field) -> some View {
        VStack(alignment: .leading, spacing: Metrics.colorFieldCaptionSpacing) {
            Text(caption)
                .lightingFieldCaption()
            TextField("", text: text)
                .numberField(ink: ink, isFocused: focusedField == field,
                             dimsWhenDisabled: false) { focusedField = field }
                .focused($focusedField, equals: field)
                .onSubmit { commit(field, text: text.wrappedValue) }
        }
    }

    private func commit(_ field: Field, text: String) {
        guard focusedTarget == target else { syncFields(); return }
        switch field {
        case .hex:
            guard let rgb = RGB(hex: text) else { syncFields(); return }
            apply(rgb)
        case .red:
            commitChannel(text, keyPath: \.red)
        case .green:
            commitChannel(text, keyPath: \.green)
        case .blue:
            commitChannel(text, keyPath: \.blue)
        }
    }

    private func commitChannel(_ text: String,
                               keyPath: WritableKeyPath<RGB, UInt8>) {
        guard let value = RGB.channel(text) else { syncFields(); return }
        var rgb = color.rgb
        rgb[keyPath: keyPath] = value
        apply(rgb)
    }

    private func commitFocusLoss(_ field: Field) {
        let text: String
        switch field {
        case .hex: text = hexText
        case .red: text = redText
        case .green: text = greenText
        case .blue: text = blueText
        }
        commit(field, text: text)
    }

    private func discardDraftFields() {
        if focusedField != nil { focusedField = nil }
        syncFields()
    }

    private func syncFields() {
        let rgb = color.rgb
        hexText = String(rgb.hex.dropFirst())
        redText = String(rgb.red)
        greenText = String(rgb.green)
        blueText = String(rgb.blue)
    }

    private func chip(_ rgb: RGB, hoverEnabled: Bool = true,
                      onSelect: @escaping () -> Void) -> some View {
        Button(action: onSelect) {
            EmptyView()
        }
        .buttonStyle(ColorChipStyle(fill: solidColor(rgb), hoverEnabled: hoverEnabled))
    }

    private var addButton: some View {
        Button { onAddSaved(color.rgb) } label: {
            Image(systemName: "plus")
                .font(.caption)
                .foregroundStyle(Theme.primaryText)
        }
        .buttonStyle(ColorChipStyle(fill: Theme.cardButtonBackground, isAdd: true))
    }

    private func setColor(_ next: HSVColor) {
        guard next != color else { return }
        color = next
        onChange(color.rgb)
    }

    private func apply(_ rgb: RGB) {
        color = HSVColor(rgb)
        onChange(color.rgb)
    }

    private func solidColor(_ rgb: RGB) -> Color {
        Color(.sRGB,
              red: Double(rgb.red) / 255,
              green: Double(rgb.green) / 255,
              blue: Double(rgb.blue) / 255)
    }
}

struct ColorChipStyle: ButtonStyle {
    let fill: Color
    var isAdd = false
    var hoverEnabled = true

    func makeBody(configuration: Configuration) -> some View {
        ColorChipBody(configuration: configuration, fill: fill, isAdd: isAdd,
                      hoverEnabled: hoverEnabled)
    }

    private struct ColorChipBody: View {
        let configuration: ButtonStyleConfiguration
        let fill: Color
        let isAdd: Bool
        let hoverEnabled: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            ZStack { configuration.label }
                .frame(width: Metrics.colorChipSize, height: Metrics.colorChipSize)
                .background(
                    RoundedRectangle(cornerRadius: Metrics.colorChipRadius)
                        .fill(fill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.colorChipRadius)
                        .strokeBorder(outlineColor, lineWidth: outlineWidth)
                )
                .contentShape(RoundedRectangle(cornerRadius: Metrics.colorChipRadius))
                .onHover { isHovering = $0 }
        }

        private var isHovered: Bool { !isAdd && hoverEnabled && isEnabled && isHovering }

        private var outlineColor: Color {
            if isAdd { return Theme.controlOutline }
            return isHovered ? Theme.colorSwatchHoverOutline : Theme.colorSwatchOutline
        }

        private var outlineWidth: CGFloat {
            isHovered ? Metrics.colorChipHoverOutlineWidth : Metrics.colorChipOutlineWidth
        }
    }
}
