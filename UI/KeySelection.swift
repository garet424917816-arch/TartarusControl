import Foundation

@MainActor
final class KeySelection: ObservableObject {
    @Published var selected: String?

    @Published var hovered: String?

    func hover(_ name: String?) {
        hovered = name
    }

    func toggle(_ name: String) {
        selected = selected == name ? nil : name
    }

    func clear() {
        guard selected != nil else { return }
        selected = nil
    }

    func endHover(_ name: String) {
        if hovered == name { hovered = nil }
    }
}
