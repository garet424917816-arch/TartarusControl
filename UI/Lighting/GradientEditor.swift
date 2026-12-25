import SwiftUI

struct GradientEditor: View {
    let gradient: Gradient
    let isReadOnly: Bool
    let selectedTarget: LightingTarget?
    let onSelectTarget: (LightingTarget) -> Void
    let onStopInteraction: (Int?) -> Void
    let onEdit: (Gradient) -> Void

    @Environment(\.ink) private var ink

    @State private var selectedIndex = 0
    @State private var draftStops: [GradientStop]?
    @State private var dragIndex: Int?

    private static let stripSpace = "gradient-strip"

    private var displayStops: [GradientStop] { draftStops ?? gradient.stops }

    private var sortedGradient: Gradient { Gradient(stops: displayStops) }

    private var selectedMarkerIndex: Int {
        if let dragIndex { return min(max(dragIndex, 0), displayStops.count - 1) }
        return min(max(selectedIndex, 0), gradient.stops.count - 1)
    }

    private var stripHeight: CGFloat {
        max(Metrics.gradientBarHeight, Metrics.gradientMarkerSelectedDiameter)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gradientEditorSpacing) {
            strip
            controls
        }
    }

    private var strip: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Theme.smallRadius)
                    .fill(LinearGradient(gradient: swatch(sortedGradient),
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: width, height: Metrics.gradientBarHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.smallRadius)
                            .strokeBorder(Theme.gradientStripOutline,
                                          lineWidth: Metrics.gradientStripOutlineWidth)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { point in addStop(atX: point.x, width: width) }

                ForEach(Array(displayStops.enumerated()), id: \.offset) { index, stop in
                    marker(index: index, stop: stop, width: width, height: height)
                }
            }
        }
        .frame(height: stripHeight)
        .coordinateSpace(name: Self.stripSpace)
    }

    private func marker(index: Int, stop: GradientStop, width: CGFloat, height: CGFloat) -> some View {
        let selected = index == selectedMarkerIndex
        return markerBody(selected: selected, color: Self.swatchColor(stop.color))
            .position(x: x(for: stop.position, width: width), y: height / 2)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.stripSpace))
                    .onChanged { value in
                        beginOrContinueDrag(index: index,
                                            toPosition: position(forX: value.location.x, width: width))
                    }
                    .onEnded { value in
                        endDrag(index: index,
                                toPosition: position(forX: value.location.x, width: width))
                    }
            )
    }

    @ViewBuilder
    private func markerBody(selected: Bool, color: Color) -> some View {
        if selected {
            let outer = Metrics.gradientMarkerSelectedDiameter
                + 2 * (Metrics.gradientMarkerSelectedGapWidth
                       + Metrics.gradientMarkerSelectedRingWidth
                       + Metrics.gradientMarkerSelectedDarkWidth)
            ZStack {
                Circle().fill(Theme.gradientMarkerDark).frame(width: outer, height: outer)
                Circle().fill(ink)
                    .frame(width: outer - 2 * Metrics.gradientMarkerSelectedDarkWidth,
                           height: outer - 2 * Metrics.gradientMarkerSelectedDarkWidth)
                Circle().fill(Theme.gradientMarkerGap)
                    .frame(width: outer - 2 * (Metrics.gradientMarkerSelectedDarkWidth
                                               + Metrics.gradientMarkerSelectedRingWidth),
                           height: outer - 2 * (Metrics.gradientMarkerSelectedDarkWidth
                                                + Metrics.gradientMarkerSelectedRingWidth))
                Circle().fill(color)
                    .frame(width: Metrics.gradientMarkerSelectedDiameter,
                           height: Metrics.gradientMarkerSelectedDiameter)
            }
        } else {
            let outer = Metrics.gradientMarkerDiameter
                + 2 * (Metrics.gradientMarkerRimWidth + Metrics.gradientMarkerDarkWidth)
            ZStack {
                Circle().fill(Theme.gradientMarkerDark).frame(width: outer, height: outer)
                Circle().fill(Theme.gradientMarkerRim)
                    .frame(width: outer - 2 * Metrics.gradientMarkerDarkWidth,
                           height: outer - 2 * Metrics.gradientMarkerDarkWidth)
                Circle().fill(color)
                    .frame(width: Metrics.gradientMarkerDiameter,
                           height: Metrics.gradientMarkerDiameter)
            }
        }
    }

    private var controls: some View {
        let stop = selectedMarkerIndexInGradient
        let stopColor = gradient.stops[stop].color
        return HStack(spacing: Metrics.effectButtonSpacing) {
            Button {
                removeSelected()
            } label: {
                Image(systemName: "trash")
                    .frame(width: Metrics.panelIconButtonWidth,
                           height: Metrics.buttonHeight)
            }
            .buttonStyle(PanelButtonStyle(height: Metrics.buttonHeight,
                                          paddingH: 0,
                                          hoverLightens: true))
            .disabled(isReadOnly || gradient.stops.count <= Gradient.minStops)

            ColorSwatchButton(color: Self.swatchColor(stopColor),
                              isSelected: selectedTarget == .stop(stop),
                              isDisabled: isReadOnly,
                              onSelect: { onSelectTarget(.stop(stop)) })
        }
    }

    private func addStop(atX x: CGFloat, width: CGFloat) {
        guard !isReadOnly, draftStops == nil else { return }
        guard let result = gradient.addingStop(at: position(forX: x, width: width)) else { return }
        selectedIndex = result.index
        onStopInteraction(nil)
        onEdit(result.gradient)
    }

    private func removeSelected() {
        let index = selectedMarkerIndexInGradient
        guard !isReadOnly, let result = gradient.removingStop(at: index) else { return }
        selectedIndex = min(index, result.stops.count - 1)
        onStopInteraction(nil)
        onEdit(result)
    }

    private func beginOrContinueDrag(index: Int, toPosition position: Double) {
        guard !isReadOnly else { return }
        var stops = draftStops ?? gradient.stops
        guard stops.indices.contains(index) else { return }
        if dragIndex == nil { dragIndex = index }
        stops[index].position = min(max(position, 0), 1)
        draftStops = stops
    }

    private func endDrag(index: Int, toPosition position: Double) {
        guard let stops = draftStops else { dragIndex = nil; return }
        var updated = stops
        if updated.indices.contains(index) {
            updated[index].position = min(max(position, 0), 1)
        }
        let result = Gradient(stops: updated)
        if updated.indices.contains(index) {
            let moved = updated[index]
            selectedIndex = result.stops.firstIndex(of: moved) ?? selectedIndex
        }
        draftStops = nil
        dragIndex = nil
        if result != gradient {
            onStopInteraction(nil)
            onEdit(result)
        } else {
            onStopInteraction(selectedIndex)
        }
    }

    private var selectedMarkerIndexInGradient: Int {
        min(max(selectedIndex, 0), gradient.stops.count - 1)
    }

    private var markerInset: CGFloat { Metrics.gradientMarkerSelectedDiameter / 2 }

    private func x(for position: Double, width: CGFloat) -> CGFloat {
        let travel = max(width - markerInset * 2, 1)
        return markerInset + CGFloat(position) * travel
    }

    private func position(forX x: CGFloat, width: CGFloat) -> Double {
        let travel = max(width - markerInset * 2, 1)
        return min(max(Double((x - markerInset) / travel), 0), 1)
    }

    private static func swatchColor(_ color: RGB) -> Color {
        Color(.sRGB,
              red: Double(color.red) / 255,
              green: Double(color.green) / 255,
              blue: Double(color.blue) / 255)
    }

    private func swatch(_ gradient: Gradient) -> SwiftUI.Gradient {
        SwiftUI.Gradient(stops: gradient.stops.map {
            SwiftUI.Gradient.Stop(color: Self.swatchColor($0.color),
                                  location: CGFloat($0.position))
        })
    }
}
