import Foundation

struct BindingDraft: Equatable {
    let profileId: UUID

    let keyName: String

    let layer: BindingLayer

    private(set) var action: Action?

    init(profileId: UUID, keyName: String, layer: BindingLayer = .normal, action: Action?) {
        self.profileId = profileId
        self.keyName = keyName
        self.layer = layer
        self.action = action
    }

    mutating func set(_ action: Action?) {
        self.action = action
    }

    func isDirty(comparedTo saved: Action?) -> Bool {
        action != saved
    }
}

extension BindingDraft: Codable {}
