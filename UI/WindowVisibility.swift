import Foundation

@MainActor
final class WindowVisibility: ObservableObject {
    @Published private(set) var isVisible: Bool = false

    func update(_ visible: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
    }
}
