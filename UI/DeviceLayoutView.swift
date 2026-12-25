import AppKit
import ImageIO
import SwiftUI

struct DeviceLayoutView: View {
    let map: DeviceMap
    let bindings: [String: Action]
    let accent: Color
    var ink: Color? = nil
    @ObservedObject var selection: KeySelection
    @Environment(\.profileNames) private var profileNames: [UUID: String]
    @Environment(\.macroNames) private var macroNames: [UUID: String]

    var previewEnabled: Bool = false

    var makeFillLayer: ((CGAffineTransform) -> AnyView)? = nil

    var onPaint: ((String, CGPoint) -> Void)? = nil

    var canvasZoom: CGFloat = 1

    var gridTransform: LEDGridTransform? = nil

    var centerPoint: EffectCenter? = nil

    var onCenterChange: ((EffectCenter) -> Void)? = nil

    var ownLayerKeys: Set<String>? = nil

    @State private var draggedCenter: EffectCenter? = nil

    private var layoutScale: CGFloat {
        Metrics.layoutScale * Metrics.deviceSize.width / map.layout.width
    }

    private var scale: CGFloat { layoutScale * canvasZoom }

    private var size: CGSize {
        CGSize(width: map.layout.width * layoutScale,
               height: map.layout.height * layoutScale)
    }

    private var deviceCenter: CGPoint {
        let box = map.layout.deviceBox.rect
        return CGPoint(x: box.midX, y: box.midY)
    }

    private var affine: CGAffineTransform {
        let s = scale
        let center = deviceCenter
        return CGAffineTransform(a: s, b: 0, c: 0, d: s,
                                 tx: center.x * (layoutScale - s),
                                 ty: center.y * (layoutScale - s))
    }

    private func screenPoint(_ point: CGPoint) -> CGPoint { point.applying(affine) }
    private func layoutPoint(_ point: CGPoint) -> CGPoint { point.applying(affine.inverted()) }

    @MainActor private static var renderCache: [String: CGImage] = [:]

    private var renderImage: CGImage? {
        let key = map.image.file
        if let cached = Self.renderCache[key] { return cached }
        guard let url = map.imageURL(), let decoded = Self.decodeRender(at: url) else { return nil }
        Self.renderCache[key] = decoded
        return decoded
    }

    private static func decodeRender(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let loaded = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }

        let width = loaded.width
        let height = loaded.height
        let space = loaded.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return loaded }
        context.draw(loaded, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? loaded
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            canvasLayer
            ZStack(alignment: .topLeading) {
                imageLayer
                if !previewEnabled {
                    ForEach(map.regions, id: \.name) { region in
                        lightShape(region)
                    }
                }
            }
            .compositingGroup()

            if let fillLayer = makeFillLayer?(affine) {
                fillLayer
            }

            ForEach(map.regions, id: \.name) { region in
                outlineShape(region)
            }

            if let tooltip = tooltip() {
                tooltipView(tooltip)
            }

            centerMarker
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): selection.hovered = key(at: point)?.name
            case .ended: selection.hovered = nil
            }
        }
        .onTapGesture { point in
            if let onPaint {
                if let region = region(at: point), map.ledByName[region.name] != nil {
                    onPaint(region.name, point)
                }
            } else if let key = key(at: point) {
                selection.toggle(key.name)
            }
        }
        .gesture(centerDragGesture, including: centerDragEnabled ? .all : .subviews)
    }

    @ViewBuilder
    private var canvasLayer: some View {
        if let corners = canvasCorners {
            let shape = CanvasShape(corners: corners)
            shape
                .fill(Theme.border.opacity(Metrics.canvasFillOpacity))
                .overlay(
                    shape.stroke(Theme.border.opacity(Metrics.canvasBorderOpacity),
                                 lineWidth: Metrics.canvasBorderWidth)
                )
                .clipped()
                .allowsHitTesting(false)
        }
    }

    private var canvasCorners: [CGPoint]? {
        guard gridTransform != nil else { return nil }
        let rect = canvasRect
        return [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY),
        ].map(screenPoint)
    }

    private var canvasRect: CGRect {
        let half = Metrics.canvasSide / 2
        let center = deviceCenter
        return CGRect(x: center.x - half, y: center.y - half,
                      width: Metrics.canvasSide, height: Metrics.canvasSide)
    }

    private func clampToCanvas(_ point: CGPoint) -> CGPoint {
        let rect = canvasRect
        return CGPoint(x: min(max(point.x, rect.minX), rect.maxX),
                       y: min(max(point.y, rect.minY), rect.maxY))
    }

    @ViewBuilder
    private var imageLayer: some View {
        if let render = renderImage {
            let width = map.layout.width * scale
            let height = map.layout.height * scale
            let origin = screenPoint(.zero)
            DeviceRenderLayer(image: render,
                              width: width,
                              height: height,
                              position: CGPoint(x: origin.x + width / 2,
                                                y: origin.y + height / 2))
                .equatable()
        } else {
            Text(String(localized: "Device image \(map.image.file) not found."))
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    @ViewBuilder
    private var centerMarker: some View {
        if let transform = gridTransform, let displayCenter = displayedCenter {
            let screen = screenPoint(transform.layoutPoint(for: displayCenter))
            let edge = edgePoint(for: screen)
            if edge == screen {
                ZStack {
                    CenterPulseView(color: accent)
                        .frame(width: Metrics.centerPointDiameter,
                               height: Metrics.centerPointDiameter)
                    Circle().fill(Theme.windowBackground)
                    Circle().stroke(Theme.primaryText, lineWidth: Metrics.centerPointOuterRingWidth)
                    Circle().inset(by: Metrics.centerPointOuterRingWidth)
                        .stroke(accent, lineWidth: Metrics.centerPointRingWidth)
                    Rectangle().fill(accent)
                        .frame(width: Metrics.centerPointRingWidth,
                               height: Metrics.centerPointDiameter / 2)
                    Rectangle().fill(accent)
                        .frame(width: Metrics.centerPointDiameter / 2,
                               height: Metrics.centerPointRingWidth)
                    Circle().fill(accent)
                        .frame(width: Metrics.centerPointDotDiameter,
                               height: Metrics.centerPointDotDiameter)
                }
                .frame(width: Metrics.centerPointDiameter, height: Metrics.centerPointDiameter)
                .shadow(color: Theme.tooltipBackground, radius: Metrics.centerPointShadowRadius)
                .position(screen)
                .allowsHitTesting(false)
            } else {
                Image(systemName: "arrowtriangle.right.fill")
                    .font(.system(size: Metrics.centerPointArrowSize))
                    .foregroundStyle(accent)
                    .rotationEffect(.radians(atan2(screen.y - edge.y, screen.x - edge.x)))
                    .position(edge)
                    .allowsHitTesting(false)
            }
        }
    }

    private func edgePoint(for screen: CGPoint) -> CGPoint {
        let inset = Metrics.centerPointDiameter / 2
        return CGPoint(x: min(max(screen.x, inset), size.width - inset),
                       y: min(max(screen.y, inset), size.height - inset))
    }

    private var displayedCenter: EffectCenter? {
        guard let transform = gridTransform,
              let center = draggedCenter ?? centerPoint else { return nil }
        return transform.center(forLayoutPoint: clampToCanvas(transform.layoutPoint(for: center)))
    }

    private var centerDragEnabled: Bool {
        onCenterChange != nil && gridTransform != nil
    }

    private var centerDragGesture: some Gesture {
        DragGesture(minimumDistance: Metrics.centerDragMinimum)
            .onChanged { value in updateDraggedCenter(at: value.location) }
            .onEnded { value in commitDraggedCenter(at: value.location) }
    }

    private func canvasGridCenter(at viewPoint: CGPoint) -> EffectCenter? {
        guard let transform = gridTransform else { return nil }
        return transform.center(forLayoutPoint: clampToCanvas(layoutPoint(viewPoint)))
    }

    private func updateDraggedCenter(at viewPoint: CGPoint) {
        guard let center = canvasGridCenter(at: viewPoint) else { return }
        draggedCenter = center
    }

    private func commitDraggedCenter(at viewPoint: CGPoint) {
        guard let center = canvasGridCenter(at: viewPoint) else {
            draggedCenter = nil
            return
        }
        draggedCenter = nil
        onCenterChange?(center)
    }

    @ViewBuilder
    private func lightShape(_ region: DeviceMap.Region) -> some View {
        let state = state(of: region)
        let shape = RegionShape(outline: region.outline, transform: affine)
        ZStack(alignment: .topLeading) {
            switch state.light {
            case .some(.assigned):
                shape.fill(accent.opacity(Metrics.keyLightTintOpacity))
                    .blendMode(.color)
                shape.stroke(accent.opacity(Metrics.keyLightRimOpacity),
                             style: StrokeStyle(
                                 lineWidth: Metrics.keyLightRimWidth * scale,
                                 lineJoin: .round))
                    .blur(radius: Metrics.keyLightRimBlur)
            case .some(.disabled):
                shape.fill(Color.black.opacity(Metrics.keyDisabledOpacity))
            case .some(.factory), .none:
                EmptyView()
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: Theme.transition), value: state.light)
    }

    @ViewBuilder
    private func outlineShape(_ region: DeviceMap.Region) -> some View {
        let shape = RegionShape(outline: region.outline, transform: affine)
        let state = state(of: region)
        let contour = ink ?? accent
        let selected = state.selected
        let hovered = !selected && state.hovered
        let color: Color = selected ? contour
            : (hovered ? contour.opacity(Metrics.keyHoverStrokeOpacity) : .clear)
        let width = (selected ? Metrics.keySelectedStrokeWidth
            : Metrics.keyHoverStrokeWidth) * scale
        shape
            .stroke(color, style: StrokeStyle(lineWidth: width, lineJoin: .round))
            .shadow(color: selected ? accent : .clear,
                    radius: selected ? Metrics.keySelectedGlowRadius * scale : 0)
            .allowsHitTesting(false)
            .animation(.easeOut(duration: Theme.transition), value: state)
    }

    private func region(at point: CGPoint) -> DeviceMap.Region? {
        let inLayout = layoutPoint(point)
        return map.regions
            .filter { $0.outline.contains(inLayout) }
            .min { $0.outline.boundingBoxOfPath.area < $1.outline.boundingBoxOfPath.area }
    }

    private func key(at point: CGPoint) -> DeviceMap.Key? {
        guard let hit = region(at: point) else { return nil }
        return map.keys(in: hit).first
    }

    private struct RegionState: Equatable {
        let light: BindingState?
        let selected: Bool
        let hovered: Bool
    }

    private func state(of region: DeviceMap.Region) -> RegionState {
        let members = map.keys(in: region)
        let states = members.map {
            KeyAssignment.displayState(bindings[$0.name], for: $0,
                                       ownLayerKeys: ownLayerKeys)
        }
        let light: BindingState?
        if states.contains(.assigned) {
            light = .assigned
        } else if !states.isEmpty && states.allSatisfy({ $0 == .disabled }) {
            light = .disabled
        } else {
            light = nil
        }
        return RegionState(
            light: light,
            selected: members.contains { $0.name == selection.selected },
            hovered: members.contains { $0.name == selection.hovered }
        )
    }

    private struct Tooltip {
        let text: String
        let position: CGPoint
    }

    private func tooltip() -> Tooltip? {
        guard let hovered = selection.hovered,
              let key = map.key(named: hovered),
              let region = map.region(for: key) else { return nil }

        let box = region.outline.boundingBoxOfPath
        let text = "\(key.label) · \(KeyAssignment.displayName(bindings[key.name], for: key, profileNames: profileNames, macroNames: macroNames))"

        let center = screenPoint(CGPoint(x: box.midX, y: box.midY)).x
        let half = min(CGFloat(text.count) * 6 / 2 + 8, size.width / 2)
        let x = min(max(center, half), max(size.width - half, half))
        let top = screenPoint(CGPoint(x: box.minX, y: box.minY)).y
        let bottom = screenPoint(CGPoint(x: box.maxX, y: box.maxY)).y
        let y = top - 14 < 12 ? bottom + 14 : top - 14
        return Tooltip(text: text, position: CGPoint(x: x, y: y))
    }

    private func tooltipView(_ tooltip: Tooltip) -> some View {
        Text(tooltip.text)
            .font(.caption)
            .foregroundStyle(Theme.primaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: Theme.smallRadius)
                    .fill(Theme.tooltipBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.smallRadius)
                    .stroke(Theme.border)
            )
            .fixedSize()
            .position(tooltip.position)
            .allowsHitTesting(false)
    }
}

struct PreviewFillLayer: View {
    @ObservedObject var preview: LightingPreviewModel

    private struct FillShape {
        let name: String
        let path: Path
        let led: Bool
    }

    private let shapes: [FillShape]
    private let scale: CGFloat

    init(preview: LightingPreviewModel, map: DeviceMap, transform: CGAffineTransform) {
        self.preview = preview
        self.scale = transform.a
        shapes = map.regions.map { region in
            FillShape(name: region.name,
                      path: Path(region.outline).applying(transform),
                      led: map.ledByName[region.name] != nil)
        }
    }

    private struct LEDLight {
        let color: Color
        let level: Double
        let white: Double

        init(_ rgb: RGB?) {
            let rgb = rgb ?? RGB(red: 0, green: 0, blue: 0)
            let top = Double(max(rgb.red, rgb.green, rgb.blue))
            level = (top / 255).squareRoot()
            white = top == 0 ? 0
                : level * Double(min(rgb.red, rgb.green, rgb.blue)) / top
            color = top == 0 ? .black
                : Color(.sRGB, red: Double(rgb.red) / top,
                        green: Double(rgb.green) / top,
                        blue: Double(rgb.blue) / top)
        }
    }

    var body: some View {
        let lights = preview.ledRGB.map { frame in
            shapes.map { (path: $0.path, light: $0.led ? LEDLight(frame[$0.name]) : nil) }
        } ?? []
        let isFire = preview.isFire
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for (path, light) in lights {
                    guard let light else {
                        context.fill(path, with: .color(.black.opacity(Metrics.previewDimOpacity)))
                        continue
                    }
                    if light.level < 1 {
                        context.fill(path, with: .color(.black.opacity(
                            Metrics.keyDisabledOpacity * (1 - light.level))))
                    }
                    if light.white > 0 {
                        context.fill(path, with: .color(.white.opacity(
                            Metrics.previewWhiteOpacity * light.white)))
                    }
                    if isFire, light.level > 0 {
                        context.fill(path, with: .color(light.color.opacity(
                            Metrics.previewFireOpacity * light.level)))
                    }
                }
                let style = StrokeStyle(lineWidth: Metrics.keyLightRimWidth * scale,
                                        lineJoin: .round)
                context.addFilter(.blur(radius: Metrics.keyLightRimBlur))
                context.drawLayer { rim in
                    for (path, light) in lights {
                        guard let light, light.level > 0 else { continue }
                        rim.stroke(path, with: .color(light.color.opacity(
                            Metrics.keyLightRimOpacity * light.level)), style: style)
                    }
                }
            }
            Canvas { context, _ in
                for (path, light) in lights {
                    guard let light, light.level > 0 else { continue }
                    context.fill(path, with: .color(light.color.opacity(
                        Metrics.keyLightTintOpacity * light.level)))
                }
            }
            .blendMode(.color)
        }
        .allowsHitTesting(false)
    }
}

private struct DeviceRenderLayer: View, Equatable {
    let image: CGImage
    let width: CGFloat
    let height: CGFloat
    let position: CGPoint

    nonisolated static func == (lhs: DeviceRenderLayer, rhs: DeviceRenderLayer) -> Bool {
        lhs.image === rhs.image
            && lhs.width == rhs.width
            && lhs.height == rhs.height
            && lhs.position == rhs.position
    }

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .frame(width: width, height: height)
            .position(position)
    }
}

struct RegionShape: Shape {
    let outline: Path
    let transform: CGAffineTransform

    init(outline: CGPath, transform: CGAffineTransform) {
        self.outline = Path(outline)
        self.transform = transform
    }

    func path(in rect: CGRect) -> Path {
        outline.applying(transform)
    }
}

struct CanvasShape: Shape {
    let corners: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = corners.first else { return path }
        path.move(to: first)
        for point in corners.dropFirst() {
            path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }
}

extension CGRect {
    var area: CGFloat { width * height }
}

private struct CenterPulseView: NSViewRepresentable {
    let color: Color

    func makeNSView(context: Context) -> PulseLayerView {
        let view = PulseLayerView()
        view.accent = color
        return view
    }

    func updateNSView(_ nsView: PulseLayerView, context: Context) {
        nsView.accent = color
    }

    final class PulseLayerView: NSView {
        var accent: Color = .accentColor {
            didSet { updateStrokeColor() }
        }

        private let rings = [CAShapeLayer(), CAShapeLayer()]
        private var configuredSide: CGFloat = 0
        private var appliedAccent: Color?
        private static let animationKey = "centerPulse"

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            configureRings()
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
            wantsLayer = true
            configureRings()
        }

        override func makeBackingLayer() -> CALayer {
            let backing = CALayer()
            backing.masksToBounds = false
            return backing
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            configureRings()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            updateContentsScale()
            configureRings()
            startAnimations()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            updateContentsScale()
        }

        private func updateContentsScale() {
            guard let scale = window?.backingScaleFactor else { return }
            for ring in rings { ring.contentsScale = scale }
        }

        private func configureRings() {
            guard let layer else { return }
            for ring in rings where ring.superlayer == nil {
                ring.fillColor = nil
                ring.lineWidth = Metrics.centerPointPulseWidth
                layer.addSublayer(ring)
            }
            updateStrokeColor()

            let side = min(bounds.width, bounds.height)
            guard side > 0 else { return }
            let changed = side != configuredSide
            configuredSide = side
            let rect = CGRect(x: (bounds.width - side) / 2,
                              y: (bounds.height - side) / 2,
                              width: side, height: side)
            let path = CGPath(ellipseIn: CGRect(origin: .zero, size: rect.size),
                              transform: nil)
            for ring in rings {
                ring.frame = rect
                ring.path = path
            }
            if changed, window != nil { startAnimations() }
        }

        private func updateStrokeColor() {
            guard accent != appliedAccent else { return }
            appliedAccent = accent
            let color = NSColor(accent).cgColor
            for ring in rings { ring.strokeColor = color }
        }

        private func startAnimations() {
            let duration = Metrics.centerPointPulseDuration
            let start = CACurrentMediaTime()
            for (index, ring) in rings.enumerated() {
                ring.removeAnimation(forKey: Self.animationKey)
                let group = CAAnimationGroup()
                group.animations = [pulse(from: 1, to: Metrics.centerPointPulseScale,
                                          keyPath: "transform.scale"),
                                    pulse(from: 1, to: 0, keyPath: "opacity")]
                group.duration = duration
                group.repeatCount = .infinity
                group.beginTime = index == 0 ? start : start + duration / 2
                ring.add(group, forKey: Self.animationKey)
            }
        }

        private func pulse(from: CGFloat, to: CGFloat, keyPath: String) -> CABasicAnimation {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = from
            animation.toValue = to
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            return animation
        }
    }
}

private struct ProfileNamesKey: EnvironmentKey {
    static let defaultValue: [UUID: String] = [:]
}

private struct MacroNamesKey: EnvironmentKey {
    static let defaultValue: [UUID: String] = [:]
}

extension EnvironmentValues {
    var profileNames: [UUID: String] {
        get { self[ProfileNamesKey.self] }
        set { self[ProfileNamesKey.self] = newValue }
    }

    var macroNames: [UUID: String] {
        get { self[MacroNamesKey.self] }
        set { self[MacroNamesKey.self] = newValue }
    }
}
