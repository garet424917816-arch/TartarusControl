import Foundation

struct Wave2: HostEffect {
    private let settings: Wave2Settings

    init(settings: Wave2Settings) {
        self.settings = settings
    }

    static func rate(speed: Int) -> Double {
        let table = Timings.Wave2.speedTable
        guard let first = table.first, let last = table.last else { return 0 }
        if speed <= first.speed { return first.rate }
        if speed >= last.speed { return last.rate }
        for index in 0..<(table.count - 1) {
            let lower = table[index], upper = table[index + 1]
            guard speed >= lower.speed, speed <= upper.speed else { continue }
            let span = Double(upper.speed - lower.speed)
            let weight = span > 0 ? Double(speed - lower.speed) / span : 0
            return lower.rate + (upper.rate - lower.rate) * weight
        }
        return last.rate
    }

    mutating func nextFrame(at time: TimeInterval) -> Frame {
        let time = time.isFinite ? max(time, 0) : 0
        let angle = Double(settings.angle) * Double.pi / 180
        let sinAngle = sin(angle), cosAngle = cos(angle)
        let scale = 100 / Double(settings.width)
        let rate = Wave2.rate(speed: settings.speed)
        let cycle = 1 + Double(settings.pauseSeconds) * rate * scale
        let split = settings.split
        var frame = Frame()
        for row in 0..<Frame.rows {
            for column in 0..<Frame.columns {
                let x = Double(column), y = Double(row)
                let distance: Double
                if split {
                    let dx = (x - Timings.Wave2.splitCenterColumn) / Timings.Wave2.spanColumns
                    let dy = (y - Timings.Wave2.splitCenterRow) / Timings.Wave2.spanRows
                    distance = abs(sinAngle * dx - cosAngle * dy)
                } else {
                    let dx = x / Timings.Wave2.spanColumns
                    let dy = y / Timings.Wave2.spanRows
                    distance = sinAngle * dx - cosAngle * dy
                }
                let u = scale * (distance - rate * time)
                let q = Wave2.modulo(u, cycle)
                frame[row, column] = q < 1 ? settings.gradient.color(at: q) : .black
            }
        }
        return frame
    }

    private static func modulo(_ x: Double, _ modulus: Double) -> Double {
        var value = x - modulus * (x / modulus).rounded(.down)
        if value < 0 { value += modulus }
        if value >= modulus { value -= modulus }
        return value
    }
}
