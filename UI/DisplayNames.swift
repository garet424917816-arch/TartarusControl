import AppKit
import Foundation

@MainActor
enum DisplayNames {
    private static var appNames: [String: String] = [:]

    static func appName(forBundleId id: String) -> String? {
        if let cached = appNames[id] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            return nil
        }
        let name = FileManager.default.displayName(atPath: url.path)
        appNames[id] = name
        return name
    }

    static func rememberApplication(at url: URL, bundleId: String) {
        appNames[bundleId] = FileManager.default.displayName(atPath: url.path)
    }
}

extension KeyAssignment {
    @MainActor
    static func displayName(_ action: Action?, for key: DeviceMap.Key,
                            profileNames: [UUID: String],
                            macroNames: [UUID: String],
                            shortMouse: Bool = false) -> String {
        switch action {
        case .profileSwitch(let id)?:
            guard let name = profileNames[id] else {
                return String(localized: "profile not found")
            }
            return String(localized: "profile \(name)")
        case .launchApp(let id)?:
            guard let name = DisplayNames.appName(forBundleId: id) else {
                return String(localized: "app not found (\(id))")
            }
            return String(localized: "launch \(name)")
        case .macro(let id, let playback)?:
            let name = macroNames[id] ?? String(localized: "(no longer exists)")
            return String(localized: "\(name) · \(playback.describe)")
        case .mouseButton(let button, let modifiers)? where shortMouse:
            return String(localized: "\(modifiers.symbols)\(button.label) button")
        case nil where shortMouse:
            guard let button = factoryMouseButton(for: key) else {
                return describe(nil, for: key)
            }
            return displayName(.mouseButton(button: button, modifiers: []), for: key,
                               profileNames: profileNames, macroNames: macroNames,
                               shortMouse: true)
        default:
            return describe(action, for: key)
        }
    }
}
