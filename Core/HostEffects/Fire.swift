import Foundation

struct Fire: HostEffect {
    private let seed: UInt64
    private let settings: FireSettings

    init(seed: UInt64, settings: FireSettings = .default) {
        self.seed = seed
        self.settings = settings
    }

    mutating func nextFrame(at time: TimeInterval) -> Frame {
        let time = time.isFinite ? max(time, 0) : 0
        let riseTime = Timings.Fire.risePerStep * settings.stepInterval
        let intensity = settings.intensity
        var frame = Frame()
        for row in 0..<Frame.rows {
            let x = time / riseTime + Double(row)
            for column in 0..<Frame.columns {
                let field = Self.field(seed: seed, column: column, x: x)
                let brightness = Self.brightness(row: row, field: field, intensity: intensity)
                let hueNoise = Self.noise(seed: seed ^ Timings.Fire.hueNoiseSeed,
                                          column: column + Timings.Fire.hueColumnOffset,
                                          x: x, pitch: Timings.Fire.huePitch)
                let height = min(max(Timings.Fire.rowHeight[row]
                                     + Timings.Fire.hueSpread * hueNoise, 0), 1)
                frame[row, column] = Self.color(hot: settings.hot, cold: settings.cold,
                                                height: height, brightness: brightness)
            }
        }
        return frame
    }

    private static func brightness(row: Int, field: Double, intensity: Double) -> Double {
        let raw = Timings.Fire.brightnessRows[row]
            + Timings.Fire.brightnessGain * field
        return min(max(raw * amplification(field: field, intensity: intensity),
                       Timings.Fire.brightnessFloor),
                   Timings.Fire.brightnessCeiling)
    }

    private static func amplification(field: Double, intensity: Double) -> Double {
        guard intensity > 0, field < Timings.Fire.intensityReference else { return 1 }
        let ramp = min(max((Timings.Fire.intensityReference - field)
                           / Timings.Fire.intensityFalloff, 0), 1)
        return 1 - intensity * Timings.Fire.intensityDepth * ramp
    }

    private static func field(seed: UInt64, column: Int, x: Double) -> Double {
        noise(seed: seed, column: column, x: x, pitch: Timings.Fire.longPitch)
            + Timings.Fire.shortWeight
            * noise(seed: seed, column: column, x: x, pitch: Timings.Fire.shortPitch)
    }

    private static func noise(seed: UInt64, column: Int, x: Double, pitch: Double) -> Double {
        let u = x / pitch
        guard u.isFinite, let node = Int(exactly: u.rounded(.down)) else { return 0 }
        let fraction = u - Double(node)
        let start = nodeValue(seed: seed, column: column, node: node)
        let end = nodeValue(seed: seed, column: column, node: node + 1)
        let smooth = fraction * fraction * (3 - 2 * fraction)
        return start + (end - start) * smooth
    }

    private static func nodeValue(seed: UInt64, column: Int, node: Int) -> Double {
        var z = seed &* 0x9E37_79B9_7F4A_7C15
        z ^= UInt64(bitPattern: Int64(column)) &* 0xBF58_476D_1CE4_E5B9
        z ^= UInt64(bitPattern: Int64(node)) &* 0x94D0_49BB_1331_11EB
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) * (1.0 / 9_007_199_254_740_992.0) * 2 - 1
    }

    private static func color(hot: RGB, cold: RGB, height: Double, brightness: Double) -> RGB {
        func channel(_ start: UInt8, _ end: UInt8) -> UInt8 {
            let value = (Double(start) + (Double(end) - Double(start)) * height) * brightness
            return UInt8(min(max(value.rounded(), 0), 255))
        }
        return RGB(red: channel(hot.red, cold.red),
                   green: channel(hot.green, cold.green),
                   blue: channel(hot.blue, cold.blue))
    }
}
