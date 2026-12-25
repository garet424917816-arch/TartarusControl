import Foundation
import ServiceManagement

@MainActor
final class LaunchAtLogin: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var lastError: String?

    @Published private(set) var statusText = ""

    static let installedPath = "/Applications/TartarusControl.app"

    let isInstalled: Bool

    let bundlePath: String

    private static let didConfigureKey = "didConfigureLaunchAtLogin"

    init() {
        bundlePath = Bundle.main.bundleURL.standardizedFileURL.path
        isInstalled = bundlePath == Self.installedPath
        refresh()
        log("автозапуск при старті: «\(statusText)», шлях \(bundlePath)")
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        let enabled = status == .enabled
        let text = Self.describe(status)
        if enabled != isEnabled { isEnabled = enabled }
        if text != statusText { statusText = text }
    }

    var statusExplanation: String? {
        switch SMAppService.mainApp.status {
        case .enabled, .notRegistered: return nil
        default: return statusText
        }
    }

    private static func describe(_ status: SMAppService.Status) -> String {
        switch status {
        case .enabled: return String(localized: "enabled")
        case .notRegistered: return String(localized: "not registered")
        case .requiresApproval:
            return String(localized: "registered, but awaiting approval: System Settings → General → Login Items & Extensions, turn on Tartarus Control")
        case .notFound: return String(localized: "the system cannot find the bundle at this path")
        @unknown default: return String(localized: "unknown registration state")
        }
    }

    func enableOnFirstLaunchIfInstalled() {
        guard isInstalled, !UserDefaults.standard.bool(forKey: Self.didConfigureKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.didConfigureKey)
        setEnabled(true)
    }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(true, forKey: Self.didConfigureKey)
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
            refresh()
            log("автозапуск: намір \(enabled ? "увімкнути" : "вимкнути"), "
                + "стан «\(statusText)», шлях \(bundlePath)")
        } catch {
            lastError = error.localizedDescription
            log("автозапуск не перемкнувся: \(error.localizedDescription)")
        }
        refresh()
    }

    var pathWarning: String? {
        guard isEnabled, !isInstalled else { return nil }
        return String(localized: "Launch at login is registered from \(bundlePath). Registration keeps that path, so moving or removing this folder will silently break it. Move the app to /Applications.")
    }

    private func log(_ message: String) {
        DiagnosticLog.write(message, to: .engine)
    }
}
