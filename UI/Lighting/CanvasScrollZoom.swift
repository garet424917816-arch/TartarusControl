import AppKit
import SwiftUI

struct CanvasScrollZoomCatcher: NSViewRepresentable {
    let isEnabled: Bool
    let onZoom: (CGFloat) -> Void

    func makeNSView(context: Context) -> View {
        let view = View()
        view.isEnabled = isEnabled
        view.onZoom = onZoom
        return view
    }

    func updateNSView(_ nsView: View, context: Context) {
        nsView.isEnabled = isEnabled
        nsView.onZoom = onZoom
    }

    final class View: NSView {
        var isEnabled = false
        var onZoom: ((CGFloat) -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { removeMonitor() } else { installMonitor() }
        }

        isolated deinit {
            removeMonitor()
        }

        private func installMonitor() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
                guard let self, self.handle(event) else { return event }
                return nil
            }
        }

        private func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard isEnabled, event.window === window else { return false }
            var direction = event.scrollingDeltaY
            if event.isDirectionInvertedFromDevice { direction = -direction }
            guard direction != 0 else { return false }
            let steps = event.hasPreciseScrollingDeltas
                ? direction / Metrics.canvasPreciseScrollPerStep
                : (direction > 0 ? 1 : -1)
            onZoom?(steps)
            return true
        }
    }
}
