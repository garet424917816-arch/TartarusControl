import AppKit
import Foundation

@MainActor
final class KeystrokeRecorder: ObservableObject {
    @Published private(set) var isRecording = false

    static let cancelKeyCode: CGKeyCode = 53

    private var monitor: Any?
    private var capture: ((CGKeyCode, Action.Modifiers) -> Void)?
    private var finish: (() -> Void)?

    func start(capture: @escaping (CGKeyCode, Action.Modifiers) -> Void,
               finish: @escaping () -> Void) {
        cancel()
        self.capture = capture
        self.finish = finish
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            self?.handle(event)
            return nil
        }
    }

    func cancel() {
        guard isRecording else { return }
        stopMonitor()
        let finish = self.finish
        self.capture = nil
        self.finish = nil
        isRecording = false
        finish?()
    }

    private func handle(_ event: NSEvent) {
        let code = CGKeyCode(event.keyCode)
        let modifiers = Self.modifiers(of: event)

        guard code != Self.cancelKeyCode || !modifiers.isEmpty else {
            cancel()
            return
        }

        let capture = self.capture
        stopMonitor()
        let finish = self.finish
        self.capture = nil
        self.finish = nil
        isRecording = false
        capture?(code, modifiers)
        finish?()
    }

    private func stopMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    isolated deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        let finish = self.finish
        capture = nil
        self.finish = nil
        finish?()
    }

    static func modifiers(of event: NSEvent) -> Action.Modifiers {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var result: Action.Modifiers = []
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.command) { result.insert(.command) }
        return result
    }
}
