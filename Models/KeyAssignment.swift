import CoreGraphics
import Foundation

enum BindingState: Equatable {
    case assigned
    case factory
    case disabled
}

enum KeyAssignment {
    static func factoryAction(for key: DeviceMap.Key) -> Action? {
        switch key.trigger {
        case .key(let code), .modifier(let code):
            return .keystroke(keyCode: code, modifiers: [])
        case .wheel, .mouseButton:
            return nil
        }
    }

    static func factoryMouseButton(for key: DeviceMap.Key) -> Action.MouseButton? {
        switch key.trigger {
        case .mouseButton(let number, _):
            return Action.MouseButton(hidButtonNumber: number)
        case .key, .modifier, .wheel:
            return nil
        }
    }

    static func factoryBindings(_ map: DeviceMap) -> [String: Action] {
        var result: [String: Action] = [:]
        for key in map.keys {
            if let action = factoryAction(for: key) { result[key.name] = action }
        }
        return result
    }

    static func isFactory(_ action: Action?, for key: DeviceMap.Key) -> Bool {
        action == factoryAction(for: key)
    }

    static func state(_ action: Action?, for key: DeviceMap.Key) -> BindingState {
        if case .some(.none) = action { return .disabled }
        if let action {
            return isFactory(action, for: key) ? .factory : .assigned
        }
        switch key.trigger {
        case .key, .modifier: return .disabled
        case .wheel, .mouseButton: return .factory
        }
    }

    static func displayState(_ action: Action?, for key: DeviceMap.Key,
                             ownLayerKeys: Set<String>?) -> BindingState {
        let state = state(action, for: key)
        guard let ownLayerKeys, !ownLayerKeys.contains(key.name) else { return state }
        return state == .assigned ? .factory : state
    }

    static func describe(_ action: Action?, for key: DeviceMap.Key) -> String {
        guard let action else {
            switch key.trigger {
            case .wheel:
                return String(localized: "scroll")
            case .mouseButton:
                guard let button = factoryMouseButton(for: key) else {
                    return String(localized: "disabled")
                }
                return Action.mouseButton(button: button, modifiers: []).describe
            case .key, .modifier:
                return String(localized: "disabled")
            }
        }
        if isFactory(action, for: key), case .keystroke(let code, _) = action {
            return KeyNames.symbol(for: code)
        }
        if action == .none { return String(localized: "disabled") }
        return action.describe
    }

    static func typeLabel(_ action: Action?, for key: DeviceMap.Key) -> String {
        switch state(action, for: key) {
        case .disabled:
            return String(localized: "Disabled")
        case .factory:
            return factoryType(key)
        case .assigned:
            guard let action else { return factoryType(key) }
            switch action {
            case .none: return String(localized: "Disabled")
            case .keystroke: return String(localized: "Keystroke")
            case .sequence: return String(localized: "Sequence")
            case .macro: return String(localized: "Macro")
            case .launchApp: return String(localized: "Launch")
            case .shellCommand: return String(localized: "Command")
            case .profileSwitch: return String(localized: "Profile")
            case .hypershiftHold: return String(localized: "Hypershift")
            case .mouseButton:
                return key.type == "MOUSE" ? factoryType(key) : String(localized: "Mouse")
            }
        }
    }

    private static func factoryType(_ key: DeviceMap.Key) -> String {
        switch key.type {
        case "MOUSE": return String(localized: "Wheel")
        case "JOYSTICK": return String(localized: "Joystick")
        default: return String(localized: "Keystroke")
        }
    }
}
