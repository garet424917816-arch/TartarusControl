import Foundation

enum BindingLayer: String, Codable, CaseIterable, Sendable {
    case normal, hypershift
}

extension Profile {
    func bindings(in layer: BindingLayer) -> [String: Action] {
        switch layer {
        case .normal: return keyBindings
        case .hypershift: return hypershiftLayer
        }
    }

    func effectiveBindings(in layer: BindingLayer) -> [String: Action] {
        switch layer {
        case .normal:
            return keyBindings
        case .hypershift:
            return keyBindings.merging(hypershiftLayer) { _, layered in layered }
        }
    }

    mutating func setBinding(_ action: Action?, for keyName: String, in layer: BindingLayer) {
        switch layer {
        case .normal:
            if let action { keyBindings[keyName] = action } else { keyBindings.removeValue(forKey: keyName) }
        case .hypershift:
            if let action { hypershiftLayer[keyName] = action } else { hypershiftLayer.removeValue(forKey: keyName) }
        }
    }

    var hypershiftHoldKeys: [String] {
        keyBindings.filter { $0.value == .hypershiftHold }.keys.sorted()
    }
}
