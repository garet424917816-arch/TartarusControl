import Foundation

enum DeviceEffectSimulator {
    static func frame(at time: TimeInterval,
                      effect: Profile.Lighting.Effect,
                      seed: UInt64,
                      leds: [DeviceMap.LED]) -> Frame? {
        switch effect {
        case .off:
            return Frame(fill: .black)
        case .staticColor(let color):
            return Frame(fill: color)
        case .customFrame(let keyColors):
            return Frame(keyColors: keyColors, leds: leds)
        case .breathing(let colors):
            return breathingFrame(colors: colors, time: time, seed: seed)
        case .spectrum:
            return spectrumFrame(time: time)
        case .wave(let direction, let speed):
            return waveFrame(direction: direction, speed: speed, time: time)
        case .reactive(let color, let duration):
            return flashFrame(colors: .one(color),
                              fadeDuration: reactiveFadeDuration(duration),
                              time: time, seed: seed)
        case .starlight(let colors, let duration):
            return flashFrame(colors: colors,
                              fadeDuration: starlightFadeDuration(duration),
                              time: time, seed: seed)
        case .fire, .wheel, .tidal, .wave2:
            return nil
        }
    }

    static func applyingBrightness(_ frame: Frame, of lighting: Profile.Lighting) -> Frame {
        let multiplier = lighting.brightnessEnabled ? Double(lighting.brightness) / 255 : 0
        var result = frame
        for index in result.cells.indices {
            result.cells[index] = scaled(result.cells[index], by: multiplier)
        }
        return result
    }

    static func isApproximate(_ effect: Profile.Lighting.Effect) -> Bool {
        switch effect {
        case .off, .staticColor, .customFrame, .fire, .wheel, .tidal, .wave2:
            return false
        case .breathing, .spectrum, .wave, .reactive, .starlight:
            return true
        }
    }

    static func isAnimated(_ effect: Profile.Lighting.Effect) -> Bool {
        switch effect {
        case .off, .staticColor, .customFrame, .fire, .wheel, .tidal, .wave2:
            return false
        case .breathing, .spectrum, .wave, .reactive, .starlight:
            return true
        }
    }

    private static func breathingFrame(colors: ColorPair, time: TimeInterval, seed: UInt64) -> Frame {
        let period = Timings.Preview.breathingPeriod
        let weight = (1 - cos(2 * Double.pi * time / period)) / 2
        let (a, b) = breathingEndpoints(colors: colors, time: time, seed: seed, period: period)
        return Frame(fill: mixed(a, b, weight: weight))
    }

    private static func breathingEndpoints(colors: ColorPair, time: TimeInterval,
                                           seed: UInt64, period: TimeInterval) -> (RGB, RGB) {
        switch colors {
        case .two(let a, let b):
            return (a, b)
        case .one(let a):
            return (a, .black)
        case .random:
            let cycle = UInt64(max(0, floor(time / period)))
            let a = deterministicColor(seed: seed, cellIndex: 0, slot: Int(clamping: cycle), tag: 1)
            let b = deterministicColor(seed: seed, cellIndex: 0, slot: Int(clamping: cycle), tag: 2)
            return (a, b)
        }
    }

    private static func spectrumFrame(time: TimeInterval) -> Frame {
        let hue = fractional(time / Timings.Preview.spectrumPeriod)
        var color = RGB.black
        color.setColor(hue: hue, saturation: 1)
        return Frame(fill: color)
    }

    private static func waveFrame(direction: HorizontalDirection, speed: UInt8, time: TimeInterval) -> Frame {
        let period = Double(speed) * Timings.Preview.waveSecondsPerSpeedStep
        var frame = Frame()
        for row in 0..<Frame.rows {
            for column in 0..<Frame.columns {
                let hue: Double
                switch direction {
                case .right:
                    hue = fractional(time / period - Double(column) / Double(Frame.columns))
                case .left:
                    hue = fractional(time / period - Double(Frame.columns - 1 - column) / Double(Frame.columns))
                }
                var color = RGB.black
                color.setColor(hue: hue, saturation: 1)
                frame[row, column] = color
            }
        }
        return frame
    }

    private static func flashFrame(colors: ColorPair, fadeDuration: TimeInterval,
                                   time: TimeInterval, seed: UInt64) -> Frame {
        let slotLength = Timings.Preview.flashSlot
        let currentSlot = Int(floor(time / slotLength))
        let lookback = Int((fadeDuration / slotLength).rounded(.up))
        var frame = Frame()

        for row in 0..<Frame.rows {
            for column in 0..<Frame.columns {
                let cellIndex = row * Frame.columns + column
                var brightest: (brightness: Double, color: RGB)?

                for slot in max(0, currentSlot - lookback)...currentSlot {
                    guard flashOccurs(seed: seed, cellIndex: cellIndex, slot: slot) else { continue }
                    let offset = unitValue(seed: seed, cellIndex: cellIndex, slot: slot, tag: 10)
                    let start = Double(slot) * slotLength + offset * slotLength
                    guard time >= start, time < start + fadeDuration else { continue }

                    let brightness = 1 - (time - start) / fadeDuration
                    if brightest == nil || brightness > brightest!.brightness {
                        let color = flashColor(colors: colors, seed: seed, cellIndex: cellIndex, slot: slot)
                        brightest = (brightness, color)
                    }
                }

                if let brightest {
                    frame[row, column] = scaled(brightest.color, by: brightest.brightness)
                }
            }
        }
        return frame
    }

    private static func flashOccurs(seed: UInt64, cellIndex: Int, slot: Int) -> Bool {
        unitValue(seed: seed, cellIndex: cellIndex, slot: slot, tag: 11) < Timings.Preview.flashChance
    }

    private static func flashColor(colors: ColorPair, seed: UInt64, cellIndex: Int, slot: Int) -> RGB {
        switch colors {
        case .one(let color):
            return color
        case .two(let first, let second):
            return unitValue(seed: seed, cellIndex: cellIndex, slot: slot, tag: 12) < 0.5 ? first : second
        case .random:
            let hue = unitValue(seed: seed, cellIndex: cellIndex, slot: slot, tag: 12)
            var color = RGB.black
            color.setColor(hue: hue, saturation: 1)
            return color
        }
    }

    private static func reactiveFadeDuration(_ duration: ReactiveDuration) -> TimeInterval {
        switch duration {
        case .short: return Timings.Preview.reactiveFadeShort
        case .mediumShort: return Timings.Preview.reactiveFadeMediumShort
        case .medium: return Timings.Preview.reactiveFadeMedium
        case .long: return Timings.Preview.reactiveFadeLong
        }
    }

    private static func starlightFadeDuration(_ duration: StarlightDuration) -> TimeInterval {
        switch duration {
        case .short: return Timings.Preview.starlightFadeShort
        case .medium: return Timings.Preview.starlightFadeMedium
        case .long: return Timings.Preview.starlightFadeLong
        }
    }

    private static func deterministicColor(seed: UInt64, cellIndex: Int, slot: Int, tag: UInt64) -> RGB {
        var color = RGB.black
        color.setColor(hue: unitValue(seed: seed, cellIndex: cellIndex, slot: slot, tag: tag), saturation: 1)
        return color
    }

    private static func unitValue(seed: UInt64, cellIndex: Int, slot: Int, tag: UInt64) -> Double {
        let cell = splitMix64(UInt64(bitPattern: Int64(cellIndex)))
        let slotBits = splitMix64(UInt64(bitPattern: Int64(slot)))
        let combined = splitMix64(seed ^ cell ^ (slotBits &* 0x9E37_79B9_7F4A_7C15) ^ (tag &* 0xD1B5_4A32_D192_ED03))
        return Double(combined >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    private static func splitMix64(_ input: UInt64) -> UInt64 {
        var value = input &+ 0x9E37_79B9_7F4A_7C15
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    private static func fractional(_ x: Double) -> Double {
        let f = x - floor(x)
        return f < 0 ? f + 1 : f
    }

    private static func mixed(_ a: RGB, _ b: RGB, weight: Double) -> RGB {
        func channel(_ x: UInt8, _ y: UInt8) -> UInt8 {
            UInt8((Double(x) + (Double(y) - Double(x)) * weight).rounded())
        }
        return RGB(red: channel(a.red, b.red),
                   green: channel(a.green, b.green),
                   blue: channel(a.blue, b.blue))
    }

    private static func scaled(_ color: RGB, by factor: Double) -> RGB {
        RGB(red: UInt8((Double(color.red) * factor).rounded()),
            green: UInt8((Double(color.green) * factor).rounded()),
            blue: UInt8((Double(color.blue) * factor).rounded()))
    }
}
