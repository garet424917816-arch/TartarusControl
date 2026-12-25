import SwiftUI

enum LightingCanvas {
    static func minimumZoom(map: DeviceMap) -> CGFloat {
        let half = Metrics.canvasSide / 2
        guard half > 0 else { return 1 }
        let box = map.layout.deviceBox.rect
        let width = CGFloat(map.layout.width)
        let height = CGFloat(map.layout.height)
        let room = min(min(box.midX, width - box.midX),
                       min(box.midY, height - box.midY))
        return clamp(room / half, minimum: 0)
    }

    static func clamp(_ zoom: CGFloat, minimum: CGFloat) -> CGFloat {
        min(max(zoom, minimum), 1)
    }
}

struct CanvasZoomControls: View {
    let onZoomOut: () -> Void
    let onZoomIn: () -> Void
    let onFit: () -> Void
    let onResetCenter: () -> Void
    let canZoomOut: Bool
    let canZoomIn: Bool
    let canResetCenter: Bool

    var body: some View {
        HStack(spacing: Metrics.effectButtonSpacing) {
            iconButton(systemName: "minus", action: onZoomOut, enabled: canZoomOut)
            iconButton(systemName: "plus", action: onZoomIn, enabled: canZoomIn)
            textButton(String(localized: "Fit Device"), action: onFit, enabled: true)
            textButton(String(localized: "Reset Center"), action: onResetCenter,
                       enabled: canResetCenter)
        }
    }

    private func iconButton(systemName: String, action: @escaping () -> Void,
                            enabled: Bool) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: Metrics.panelIconButtonWidth,
                       height: Metrics.buttonHeight)
        }
        .buttonStyle(PanelButtonStyle(height: Metrics.buttonHeight,
                                      paddingH: 0,
                                      hoverLightens: true))
        .disabled(!enabled)
    }

    private func textButton(_ title: String, action: @escaping () -> Void,
                            enabled: Bool) -> some View {
        Button(action: action) {
            Text(title)
        }
        .buttonStyle(PanelButtonStyle(hoverLightens: true))
        .disabled(!enabled)
    }
}
