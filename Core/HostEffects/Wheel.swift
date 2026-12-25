import Foundation

struct Wheel: HostEffect {
    private let settings: WheelSettings

    init(settings: WheelSettings) {
        self.settings = settings
    }

    mutating func nextFrame(at time: TimeInterval) -> Frame {
        let time = time.isFinite ? max(time, 0) : 0
        let speed = Double(settings.speed)
        let signedSpeed = settings.counterclockwise ? -speed : speed
        let center = settings.center
        var frame = Frame()
        for row in 0..<Frame.rows {
            for column in 0..<Frame.columns {
                let u = Double(column) - center.column
                let v = center.row - Double(row)
                let theta = atan2(v, u) * (180 / Double.pi)
                let position = Wheel.fractional(-theta / 360 - signedSpeed * time / 360)
                frame[row, column] = settings.gradient.color(at: position)
            }
        }
        return frame
    }

    private static func fractional(_ x: Double) -> Double {
        let value = x - x.rounded(.down)
        return value < 0 ? value + 1 : value
    }
}
