import Foundation

struct Frame: Equatable, Sendable {
    static let rows = 4
    static let columns = 6

    var cells: [RGB]

    init(fill: RGB = .black) {
        cells = [RGB](repeating: fill, count: Frame.rows * Frame.columns)
    }

    subscript(row: Int, column: Int) -> RGB {
        get { cells[row * Frame.columns + column] }
        set { cells[row * Frame.columns + column] = newValue }
    }

    init(keyColors: KeyColors, leds: [DeviceMap.LED]) {
        self.init()
        for led in leds {
            guard led.row >= 0, led.row < Frame.rows,
                  led.column >= 0, led.column < Frame.columns,
                  let color = keyColors.colors[led.name] else { continue }
            self[led.row, led.column] = color
        }
    }
}

extension Frame: Codable {}

struct KeyColors: Codable, Equatable, Sendable {
    var colors: [String: RGB]

    init(colors: [String: RGB] = [:]) {
        self.colors = colors
    }

    init(from decoder: Decoder) throws {
        colors = try decoder.singleValueContainer().decode([String: RGB].self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(colors)
    }
}
