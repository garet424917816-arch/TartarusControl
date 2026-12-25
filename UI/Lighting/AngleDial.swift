import SwiftUI

struct AngleDial: View {
    @Binding var angle: Int
    let isReadOnly: Bool

    @Environment(\.ink) private var ink
    @Environment(\.accent) private var accent

    private var size: CGFloat { Metrics.angleDialSize }

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.angleDialRim)
                .frame(width: size + 2 * Metrics.angleDialRimWidth,
                       height: size + 2 * Metrics.angleDialRimWidth)
            Circle()
                .stroke(Theme.angleDialOuterRim,
                        lineWidth: Metrics.angleDialOuterRimWidth)
                .frame(width: size + 2 * Metrics.angleDialRimWidth
                            + Metrics.angleDialOuterRimWidth,
                       height: size + 2 * Metrics.angleDialRimWidth
                            + Metrics.angleDialOuterRimWidth)
                .shadow(color: Theme.angleDialShadow,
                        radius: Metrics.angleDialShadowRadius,
                        y: Metrics.angleDialShadowOffset)
            disc
            marker
            Circle()
                .fill(ink)
                .frame(width: Metrics.angleDialCenterDiameter,
                       height: Metrics.angleDialCenterDiameter)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !isReadOnly else { return }
                    angle = Self.angle(at: value.location)
                }
        )
        .opacity(isReadOnly ? Theme.controlDisabledOpacity : 1)
    }

    private var disc: some View {
        Circle()
            .fill(LinearGradient(colors: [Theme.angleDialTop, Theme.angleDialBottom],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay(
                Circle()
                    .fill(LinearGradient(colors: [Theme.angleDialHighlight, .clear],
                                         startPoint: .top, endPoint: .center))
            )
    }

    private var marker: some View {
        let radius = size / 2 - Metrics.angleDialMarkerInset
            - Metrics.angleDialMarkerHeight / 2
        return ZStack {
            RoundedRectangle(cornerRadius: Metrics.angleDialMarkerRadius)
                .fill(ink)
                .frame(width: Metrics.angleDialMarkerWidth,
                       height: Metrics.angleDialMarkerHeight)
                .shadow(color: isReadOnly ? .clear : accent,
                        radius: Metrics.angleDialMarkerGlowRadius)
                .offset(y: -radius)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(Double(angle)))
    }

    static func angle(at location: CGPoint) -> Int {
        let half = Metrics.angleDialSize / 2
        let dx = Double(location.x - half)
        let dy = Double(location.y - half)
        let degrees = atan2(dx, -dy) * 180 / Double.pi
        let modulus = 360
        return ((Int(degrees.rounded()) % modulus) + modulus) % modulus
    }
}
