import AppKit
import ApplicationServices
import Foundation
import IOKit.hid

private let axPromptOptionKey = "AXTrustedCheckOptionPrompt"

enum PermissionState: Equatable {
    case granted
    case denied
    case notDetermined

    var isGranted: Bool { self == .granted }

    var label: String {
        switch self {
        case .granted: return String(localized: "Granted")
        case .denied: return String(localized: "Denied")
        case .notDetermined: return String(localized: "Not requested")
        }
    }

    static func resolve(trusted: Bool, requestedBefore: Bool) -> PermissionState {
        if trusted { return .granted }
        return requestedBefore ? .denied : .notDetermined
    }
}

struct EngineWarnings: Equatable, Sendable {
    var deviceWatchFailed = false

    var physicalMonitorFailed = false

    var isEmpty: Bool { !deviceWatchFailed && !physicalMonitorFailed }

    var messages: [String] {
        var result: [String] = []
        if deviceWatchFailed {
            result.append(String(localized: "Device presence notifications are unavailable. Reconnecting the keypad will not be noticed, so wheel capture and lighting will not be restored."))
        }
        if physicalMonitorFailed {
            result.append(String(localized: "Physical key state is unavailable. Long holds end after 1 second."))
        }
        return result
    }
}

struct PermissionStatus: Equatable {
    let accessibility: Bool
    let inputMonitoring: Bool

    var allGranted: Bool { accessibility && inputMonitoring }

    var missingMessage: String {
        switch (accessibility, inputMonitoring) {
        case (false, false):
            return String(localized: "Input Monitoring and Accessibility permissions are missing. The engine is stopped. Grant them and restart the app.")
        case (true, false):
            return String(localized: "Input Monitoring permission is missing. The engine is stopped. Grant it and restart the app.")
        default:
            return String(localized: "Accessibility permission is missing. The engine is stopped. Grant it and press “Start”.")
        }
    }
}

@MainActor
final class Permissions: ObservableObject {
    @Published private(set) var accessibility: PermissionState = .notDetermined
    @Published private(set) var inputMonitoring: PermissionState = .notDetermined

    private static let accessibilityRequestedKey = "accessibilityRequested"

    var allGranted: Bool { accessibility.isGranted && inputMonitoring.isGranted }

    nonisolated static func currentStatus() -> PermissionStatus {
        let inputMonitoring: Bool
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: inputMonitoring = true
        default: inputMonitoring = false
        }
        return PermissionStatus(accessibility: AXIsProcessTrusted(),
                                inputMonitoring: inputMonitoring)
    }

    init() { refresh() }

    func refresh() {
        let nextAccessibility = PermissionState.resolve(
            trusted: AXIsProcessTrusted(),
            requestedBefore: UserDefaults.standard.bool(forKey: Self.accessibilityRequestedKey))
        if nextAccessibility != accessibility {
            accessibility = nextAccessibility
        }

        let nextInputMonitoring: PermissionState
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: nextInputMonitoring = .granted
        case kIOHIDAccessTypeDenied: nextInputMonitoring = .denied
        default: nextInputMonitoring = .notDetermined
        }
        if nextInputMonitoring != inputMonitoring {
            inputMonitoring = nextInputMonitoring
        }
    }

    func requestAccessibility() {
        UserDefaults.standard.set(true, forKey: Self.accessibilityRequestedKey)
        let options = [axPromptOptionKey: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        refresh()
    }

    func requestInputMonitoring() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        refresh()
    }

    func openSettings(for pane: SettingsPane) {
        guard let url = URL(string: pane.urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    func restartApp() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL,
                                           configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    enum SettingsPane {
        case accessibility
        case inputMonitoring

        var urlString: String {
            switch self {
            case .accessibility:
                return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
            case .inputMonitoring:
                return "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
            }
        }
    }
}
