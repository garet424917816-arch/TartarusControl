import AppKit
import Foundation

@MainActor
final class MacroRecorder: ObservableObject {
    @Published private(set) var isRecording = false

    private var localMonitor: Any?
    private var keyboardGlobalMonitor: Any?
    private var mouseGlobalMonitor: Any?
    private var session: MacroRecordingSession?
    private var append: (([MacroStep]) -> Void)?
    private var finish: (() -> Void)?

    private static let deviceMasks: [CGKeyCode: UInt] = [
        59: UInt(NX_DEVICELCTLKEYMASK),
        56: UInt(NX_DEVICELSHIFTKEYMASK),
        55: UInt(NX_DEVICELCMDKEYMASK),
        54: UInt(NX_DEVICERCMDKEYMASK),
        58: UInt(NX_DEVICELALTKEYMASK),
        60: UInt(NX_DEVICERSHIFTKEYMASK),
        61: UInt(NX_DEVICERALTKEYMASK),
        62: UInt(NX_DEVICERCTLKEYMASK),
    ]

    private static let capsLockKeyCode: CGKeyCode = 57

    private static let centerButtonNumber = 2

    func start(mode: MacroRecordingDelayMode,
               append: @escaping ([MacroStep]) -> Void,
               finish: @escaping () -> Void) {
        cancel()
        session = MacroRecordingSession(mode: mode)
        self.append = append
        self.finish = finish
        isRecording = true
        let keyboard: NSEvent.EventTypeMask = [.keyDown, .keyUp, .flagsChanged]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: keyboard) { [weak self] event in
            self?.handle(event)
            return nil
        }
        keyboardGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: keyboard) { [weak self] event in
            self?.handle(event)
        }
        let mouse: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp,
                                            .rightMouseDown, .rightMouseUp,
                                            .otherMouseDown, .otherMouseUp]
        mouseGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouse) { [weak self] event in
            self?.handle(event)
        }
    }

    func stop() {
        guard isRecording else { return }
        end()
    }

    func cancel() {
        guard isRecording else { return }
        end()
    }

    private func end() {
        stopMonitors()
        let released = session?.finish() ?? []
        let append = self.append
        let finish = self.finish
        session = nil
        self.append = nil
        self.finish = nil
        isRecording = false
        if !released.isEmpty { append?(released) }
        finish?()
    }

    private func stopMonitors() {
        for monitor in [localMonitor, keyboardGlobalMonitor, mouseGlobalMonitor] {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
        localMonitor = nil
        keyboardGlobalMonitor = nil
        mouseGlobalMonitor = nil
    }

    isolated deinit {
        for monitor in [localMonitor, keyboardGlobalMonitor, mouseGlobalMonitor] {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
        localMonitor = nil
        keyboardGlobalMonitor = nil
        mouseGlobalMonitor = nil
        let finish = self.finish
        session = nil
        append = nil
        self.finish = nil
        finish?()
    }

    private func handle(_ event: NSEvent) {
        guard var session, let input = Self.input(for: event) else { return }
        let steps = session.accept(input, at: event.timestamp)
        self.session = session
        if !steps.isEmpty { append?(steps) }
    }

    private static func input(for event: NSEvent) -> MacroRecordingInput? {
        switch event.type {
        case .keyDown:
            return .keyDown(keyCode: CGKeyCode(event.keyCode), isRepeat: event.isARepeat)
        case .keyUp:
            return .keyUp(keyCode: CGKeyCode(event.keyCode))
        case .flagsChanged:
            let keyCode = CGKeyCode(event.keyCode)
            if keyCode == capsLockKeyCode { return .capsLock }
            guard let mask = deviceMasks[keyCode] else { return nil }
            return .modifier(keyCode: keyCode,
                             isDown: (event.modifierFlags.rawValue & mask) != 0)
        case .leftMouseDown:
            return .mouseDown(button: .left)
        case .leftMouseUp:
            return .mouseUp(button: .left)
        case .rightMouseDown:
            return .mouseDown(button: .right)
        case .rightMouseUp:
            return .mouseUp(button: .right)
        case .otherMouseDown:
            return event.buttonNumber == centerButtonNumber ? .mouseDown(button: .center) : nil
        case .otherMouseUp:
            return event.buttonNumber == centerButtonNumber ? .mouseUp(button: .center) : nil
        default:
            return nil
        }
    }
}
