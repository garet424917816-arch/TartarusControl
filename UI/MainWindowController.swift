import AppKit
import SwiftUI

@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private let model: WindowModel

    private let visibility = WindowVisibility()

    var onClose: (() -> Void)?

    private lazy var coverage = CoverageVisibility(
        visibility: visibility,
        isCovered: { [weak self] in self?.isCoveredByOtherWindows() ?? false }
    )

    private nonisolated(unsafe) var activationObserver: NSObjectProtocol?

    private var window: NSWindow?

    private static let defaultSize = NSSize(width: 1250, height: 720)
    private static let minimumSize = NSSize(width: 1250, height: 600)
    private static let frameAutosaveName = "TartarusMainWindow"

    init(model: WindowModel) {
        self.model = model
        super.init()
        observeAppActivation()
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func show() {
        AppMenu.installIfNeeded()

        let window = self.window ?? makeWindow()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        model.setWindowVisible(true)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Tartarus Control"
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = NSColor(Theme.panelBackground)
        window.isReleasedWhenClosed = false
        window.delegate = self
        let host = NSHostingController(
            rootView: MainView(coordinator: model,
                               windowVisibility: visibility)
        )
        host.sizingOptions = []
        window.contentViewController = host
        window.setContentSize(Self.defaultSize)
        window.minSize = Self.minimumSize
        window.appearance = NSAppearance(named: .darkAqua)

        window.center()
        window.setFrameAutosaveName(Self.frameAutosaveName)
        var frame = window.frame
        if frame.width < Self.minimumSize.width || frame.height < Self.minimumSize.height {
            frame.size.width = max(frame.width, Self.minimumSize.width)
            frame.size.height = max(frame.height, Self.minimumSize.height)
            window.setFrame(frame, display: false)
        }

        self.window = window
        return window
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: max(frameSize.width, Self.minimumSize.width),
               height: max(frameSize.height, Self.minimumSize.height))
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.confirmMacroChange() else { return false }
        model.askAboutPendingDraft()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        coverage.windowClosed()
        visibility.update(false)
        model.setWindowVisible(false)

        let closing = notification.object as? NSWindow
        if let closing, window === closing {
            closing.saveFrame(usingName: Self.frameAutosaveName)
            closing.setFrameAutosaveName("")
            window = nil
        }

        onClose?()
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window else { return }
        coverage.systemVisibilityChanged(window.occlusionState.contains(.visible))
    }

    func windowDidMove(_ notification: Notification) {
        coverage.windowGeometryChanged()
    }

    func windowDidResize(_ notification: Notification) {
        coverage.windowGeometryChanged()
    }

    private func isCoveredByOtherWindows() -> Bool {
        guard let window else { return false }
        return WindowCoverage.coveredByOthers(
            windowNumber: window.windowNumber,
            ownPID: NSRunningApplication.current.processIdentifier
        )
    }

    private func observeAppActivation() {
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.adoptActivation(app) }
        }
    }

    private func adoptActivation(_ app: NSRunningApplication?) {
        guard let app else { return }
        if app.processIdentifier == NSRunningApplication.current.processIdentifier {
            coverage.ownAppActivated()
        } else {
            coverage.otherAppActivated()
        }
    }

    deinit {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }
}
