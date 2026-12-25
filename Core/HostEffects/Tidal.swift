import Foundation

struct Tidal: HostEffect {
    static let randomPalette: [RGB] = [
        RGB(red: 255, green: 0, blue: 0),
        RGB(red: 255, green: 128, blue: 0),
        RGB(red: 255, green: 255, blue: 0),
        RGB(red: 128, green: 255, blue: 0),
        RGB(red: 0, green: 255, blue: 0),
        RGB(red: 0, green: 255, blue: 128),
        RGB(red: 0, green: 255, blue: 255),
        RGB(red: 0, green: 128, blue: 255),
        RGB(red: 0, green: 0, blue: 255),
        RGB(red: 128, green: 0, blue: 255),
        RGB(red: 255, green: 0, blue: 255),
        RGB(red: 255, green: 0, blue: 128),
        RGB(red: 255, green: 128, blue: 128),
        RGB(red: 255, green: 255, blue: 128),
        RGB(red: 128, green: 255, blue: 128),
        RGB(red: 128, green: 255, blue: 255),
        RGB(red: 128, green: 128, blue: 255),
        RGB(red: 255, green: 128, blue: 255),
    ]

    private let seed: UInt64
    private let settings: TidalSettings

    init(seed: UInt64, settings: TidalSettings) {
        self.seed = seed
        self.settings = settings
    }

    mutating func nextFrame(at time: TimeInterval) -> Frame {
        let time = time.isFinite ? max(time, 0) : 0
        let angle = Timings.Tidal.foldAngleDegrees * Double.pi / 180
        let cosAngle = cos(angle), sinAngle = sin(angle)
        let waveNumber = settings.inward ? -Timings.Tidal.waveNumber : Timings.Tidal.waveNumber
        let speed = Double(settings.speed)
        let center = settings.center
        let random = Tidal.isRandom(settings.colors)
        let secondPhase = random
            ? Timings.Tidal.randomSecondPeakPhase
            : Timings.Tidal.secondPeakPhase
        var frame = Frame()
        for row in 0..<Frame.rows {
            for column in 0..<Frame.columns {
                let u = Double(column) - center.column
                let v = center.row - Double(row)
                let distance = abs(u * cosAngle - v * sinAngle)
                let travel = time * speed / Timings.Tidal.periodPerSpeed - waveNumber * distance
                let x = Tidal.fractional(travel)
                let first = Tidal.peakBrightness(x: x, phase: 0)
                let second = Tidal.peakBrightness(x: x, phase: secondPhase)
                let color: RGB
                let brightness: Double
                if first >= second {
                    brightness = first
                    color = random
                        ? Tidal.randomColor(seed: seed, travel: travel, peak: 1)
                        : Tidal.pairColor(settings.colors, second: false)
                } else {
                    brightness = second
                    color = random
                        ? Tidal.randomColor(seed: seed, travel: travel, peak: 2)
                        : Tidal.pairColor(settings.colors, second: true)
                }
                frame[row, column] = Tidal.scaled(color, by: brightness)
            }
        }
        return frame
    }

    private static func isRandom(_ colors: ColorPair) -> Bool {
        if case .random = colors { return true }
        return false
    }

    private static func peakBrightness(x: Double, phase: Double) -> Double {
        let distance = circularDistance(x, phase)
        return max(0, 1 - distance / Timings.Tidal.peakHalfWidth)
    }

    private static func circularDistance(_ x: Double, _ phase: Double) -> Double {
        let direct = abs(x - phase)
        return min(direct, 1 - direct)
    }

    private static func pairColor(_ colors: ColorPair, second: Bool) -> RGB {
        switch colors {
        case .two(let first, let secondColor):
            return second ? secondColor : first
        case .random, .one:
            return .black
        }
    }

    private static func randomColor(seed: UInt64, travel: Double, peak: Int) -> RGB {
        let phase = peak == 1 ? 0 : Timings.Tidal.randomSecondPeakPhase
        let rounded = (travel - phase + Timings.Tidal.waveRoundShift).rounded(.down)
        guard rounded.isFinite, let wave = Int(exactly: rounded) else {
            return randomPalette[0]
        }
        let number = 2 &* wave &+ (peak - 1)
        return randomPalette[waveColorIndex(seed: seed, wave: number)]
    }

    static func waveColorIndex(seed: UInt64, wave: Int) -> Int {
        var z = seed ^ (UInt64(bitPattern: Int64(wave)) &* 0x9E37_79B9_7F4A_7C15)
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Int(z % UInt64(randomPalette.count))
    }

    private static func scaled(_ color: RGB, by factor: Double) -> RGB {
        func channel(_ value: UInt8) -> UInt8 {
            UInt8(min(max((Double(value) * factor).rounded(), 0), 255))
        }
        return RGB(red: channel(color.red),
                   green: channel(color.green),
                   blue: channel(color.blue))
    }

    private static func fractional(_ x: Double) -> Double {
        let value = x - x.rounded(.down)
        return value < 0 ? value + 1 : value
    }
}
