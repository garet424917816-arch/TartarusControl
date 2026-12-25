import Foundation

struct SavedColors: Codable, Equatable, Sendable {
    static let limit = 8

    private(set) var colors: [RGB]

    init(_ colors: [RGB] = []) {
        var result: [RGB] = []
        for color in colors where result.count < Self.limit && !result.contains(color) {
            result.append(color)
        }
        self.colors = result
    }

    @discardableResult
    mutating func add(_ color: RGB) -> Bool {
        guard colors.count < Self.limit, !colors.contains(color) else { return false }
        colors.append(color)
        return true
    }

    mutating func remove(at index: Int) {
        guard colors.indices.contains(index) else { return }
        colors.remove(at: index)
    }

    private static let key = "lightingSavedColors"

    static func load(from defaults: UserDefaults = .standard) -> SavedColors {
        guard let raw = defaults.array(forKey: key) as? [String] else { return SavedColors() }
        return SavedColors(raw.compactMap { RGB(hex: $0) })
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(colors.map(\.hex), forKey: Self.key)
    }
}
