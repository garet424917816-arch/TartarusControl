import CoreGraphics
import Foundation

struct KeyReactionGeometry: Sendable {
    fileprivate struct Point: Sendable {
        let x: Double
        let y: Double

        func distance(to other: Point) -> Double {
            hypot(x - other.x, y - other.y)
        }
    }

    fileprivate struct LED: Sendable {
        let row: Int
        let column: Int
        let center: Point
    }

    static let empty = KeyReactionGeometry()

    fileprivate let keyCenters: [String: Point]
    fileprivate let leds: [LED]
    fileprivate let step: Double

    private init() {
        keyCenters = [:]
        leds = []
        step = 0
    }

    init(map: DeviceMap) {
        var regionCenters: [String: Point] = [:]
        for region in map.regions {
            let box = region.outline.boundingBoxOfPath
            guard !box.isNull, !box.isInfinite else { continue }
            regionCenters[region.name] = Point(x: box.midX, y: box.midY)
        }

        var keyCenters: [String: Point] = [:]
        for key in map.keys {
            guard let regionName = key.region, let center = regionCenters[regionName] else { continue }
            keyCenters[key.name] = center
        }

        var leds: [LED] = []
        for led in map.leds ?? [] {
            guard let center = regionCenters[led.name],
                  led.row >= 0, led.row < Frame.rows,
                  led.column >= 0, led.column < Frame.columns else { continue }
            leds.append(LED(row: led.row, column: led.column, center: center))
        }

        let step: Double
        if leds.count >= 2 {
            var nearest: [Double] = []
            nearest.reserveCapacity(leds.count)
            for index in leds.indices {
                var best = Double.infinity
                for other in leds.indices where other != index {
                    best = min(best, leds[index].center.distance(to: leds[other].center))
                }
                nearest.append(best)
            }
            nearest.sort()
            let middle = nearest.count / 2
            let median = nearest.count % 2 == 1
                ? nearest[middle]
                : (nearest[middle - 1] + nearest[middle]) / 2
            step = median > 0 ? median : 0
        } else {
            step = 0
        }

        self.keyCenters = keyCenters
        self.leds = step > 0 ? leds : []
        self.step = step
    }

    fileprivate func center(for keyName: String) -> Point? {
        keyCenters[keyName]
    }

    fileprivate func distance(from origin: Point, to led: LED) -> Double {
        origin.distance(to: led.center) / step
    }
}

struct KeyRipples: Sendable {
    private struct Ripple: Sendable {
        let origin: KeyReactionGeometry.Point
        let time: TimeInterval
        let serial: UInt64
    }

    private let style: KeyReaction
    private let speed: Double
    private let halfWidth: Double
    private let spacing: Double
    private let ringCount: Int
    private let ringDecay: [Double]
    private let lifetime: TimeInterval
    private let geometry: KeyReactionGeometry
    private let seed: UInt64
    private var ripples: [Ripple] = []
    private var nextSerial: UInt64 = 0

    init(settings: KeyReactionSettings, geometry: KeyReactionGeometry, seed: UInt64) {
        self.style = settings.style
        self.speed = settings.speed
        self.halfWidth = settings.width / 2
        self.spacing = max(Timings.KeyRipple.minSpacing, settings.width)
        self.ringCount = settings.ringCount
        self.ringDecay = (0..<settings.ringCount).map {
            pow(Timings.KeyRipple.decay, Double($0))
        }
        self.lifetime = Timings.KeyRipple.reach / settings.speed
        self.geometry = geometry
        self.seed = seed
    }

    var isSettled: Bool { ripples.isEmpty }

    mutating func press(_ keyName: String, at time: TimeInterval) {
        guard time.isFinite, geometry.step > 0, !geometry.leds.isEmpty,
              let origin = geometry.center(for: keyName) else { return }
        ripples.removeAll { time - $0.time >= lifetime }
        while ripples.count >= Timings.KeyRipple.maxActive {
            guard let oldest = ripples.indices.min(by: { left, right in
                if ripples[left].time != ripples[right].time {
                    return ripples[left].time < ripples[right].time
                }
                return ripples[left].serial < ripples[right].serial
            }) else { break }
            ripples.remove(at: oldest)
        }
        ripples.append(Ripple(origin: origin, time: time, serial: nextSerial))
        nextSerial &+= 1
    }

    mutating func compose(_ base: Frame, at time: TimeInterval) -> Frame {
        guard time.isFinite else { return base }
        ripples.removeAll { time - $0.time >= lifetime }
        guard !geometry.leds.isEmpty else { return base }
        if ripples.isEmpty && style != .light { return base }

        var result = base
        for led in geometry.leds {
            let cell = (led.row, led.column)
            let baseColor = base[cell.0, cell.1]

            guard !ripples.isEmpty else {
                result[cell.0, cell.1] = .black
                continue
            }

            let dark = style == .dark
            var best = 0.0
            var bestRipple: Ripple?
            for ripple in ripples {
                let age = time - ripple.time
                guard age >= 0, age < lifetime else { continue }
                let distance = geometry.distance(from: ripple.origin, to: led)
                let hold = dark
                    ? Self.darkHold(age: age, lifetime: lifetime)
                    : (1 - age / lifetime)
                var m = 0.0
                for ring in 0..<ringCount {
                    let radius = speed * age - Double(ring) * spacing
                    guard radius >= 0 else { continue }
                    let x = distance - radius
                    let weight: Double
                    if dark {
                        let s = abs(x) / halfWidth
                        guard s < 1 else { continue }
                        weight = s <= Timings.KeyRipple.darkCore
                            ? 1
                            : (1 + cos(Double.pi * (s - Timings.KeyRipple.darkCore)
                                / (1 - Timings.KeyRipple.darkCore))) / 2
                    } else {
                        guard abs(x) < halfWidth else { continue }
                        weight = (1 + cos(Double.pi * x / halfWidth)) / 2
                    }
                    let factor = ringDecay[ring] * weight * hold
                    m = max(m, factor)
                }
                if m > best {
                    best = m
                    bestRipple = ripple
                }
            }
            let m = min(max(best, 0), 1)

            switch style {
            case .dark:
                result[cell.0, cell.1] = m > 0
                    ? Self.scaled(baseColor, by: pow(1 - m, Timings.KeyRipple.darkGamma))
                    : baseColor
            case .light:
                result[cell.0, cell.1] = Self.scaled(baseColor, by: m)
            case .random:
                guard m > 0, let ripple = bestRipple else {
                    result[cell.0, cell.1] = baseColor
                    continue
                }
                let color = randomColor(ripple: ripple, row: led.row, column: led.column)
                result[cell.0, cell.1] = Self.mixed(baseColor, color, weight: m)
            }
        }
        return result
    }

    private static func darkHold(age: TimeInterval, lifetime: TimeInterval) -> Double {
        let q = age / lifetime
        return q <= Timings.KeyRipple.darkHold
            ? 1
            : (1 - q) / (1 - Timings.KeyRipple.darkHold)
    }

    private func randomColor(ripple: Ripple, row: Int, column: Int) -> RGB {
        let cell = UInt64(bitPattern: Int64(row * Frame.columns + column))
        let hue = Self.unitValue(seed: seed, serial: ripple.serial, cell: cell)
        var color = RGB.black
        color.setColor(hue: hue, saturation: 1)
        return color
    }

    private static func unitValue(seed: UInt64, serial: UInt64, cell: UInt64) -> Double {
        var z = seed ^ (serial &* 0x9E37_79B9_7F4A_7C15)
            ^ (cell &* 0xBF58_476D_1CE4_E5B9)
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    private static func scaled(_ color: RGB, by factor: Double) -> RGB {
        func channel(_ value: UInt8) -> UInt8 {
            UInt8(min(max((Double(value) * factor).rounded(), 0), 255))
        }
        return RGB(red: channel(color.red), green: channel(color.green), blue: channel(color.blue))
    }

    private static func mixed(_ base: RGB, _ color: RGB, weight: Double) -> RGB {
        func channel(_ start: UInt8, _ end: UInt8) -> UInt8 {
            let value = Double(start) + (Double(end) - Double(start)) * weight
            return UInt8(min(max(value.rounded(), 0), 255))
        }
        return RGB(red: channel(base.red, color.red),
                   green: channel(base.green, color.green),
                   blue: channel(base.blue, color.blue))
    }
}
