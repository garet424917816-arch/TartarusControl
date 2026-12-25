import Foundation

struct RGB: Codable, Equatable, Hashable, Sendable {
    var red: UInt8
    var green: UInt8
    var blue: UInt8

    init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    static let black = RGB(red: 0, green: 0, blue: 0)

    var hue: Double { hsv.hue }

    var saturation: Double { hsv.saturation }

    private var hsv: (hue: Double, saturation: Double, value: Double) {
        let r = Double(red) / 255, g = Double(green) / 255, b = Double(blue) / 255
        let maximum = max(r, g, b), minimum = min(r, g, b)
        let delta = maximum - minimum

        guard delta > 0 else { return (0, 0, maximum) }

        var hue: Double
        switch maximum {
        case r: hue = (g - b) / delta
        case g: hue = 2 + (b - r) / delta
        default: hue = 4 + (r - g) / delta
        }
        hue /= 6
        if hue < 0 { hue += 1 }

        return (hue, maximum > 0 ? delta / maximum : 0, maximum)
    }

    mutating func setColor(hue: Double, saturation: Double) {
        let hue = min(max(hue, 0), 1), saturation = min(max(saturation, 0), 1)
        let sector = hue * 6
        let index = Int(sector) % 6
        let fraction = sector - Double(Int(sector))

        let p = 1 - saturation
        let q = 1 - saturation * fraction
        let t = 1 - saturation * (1 - fraction)

        let (r, g, b): (Double, Double, Double)
        switch index {
        case 0: (r, g, b) = (1, t, p)
        case 1: (r, g, b) = (q, 1, p)
        case 2: (r, g, b) = (p, 1, t)
        case 3: (r, g, b) = (p, q, 1)
        case 4: (r, g, b) = (t, p, 1)
        default: (r, g, b) = (1, p, q)
        }

        red = UInt8((r * 255).rounded())
        green = UInt8((g * 255).rounded())
        blue = UInt8((b * 255).rounded())
    }

    var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }
}

struct HSVColor: Equatable, Sendable {
    var hue: Double
    var saturation: Double
    var value: Double

    init(hue: Double, saturation: Double, value: Double) {
        self.hue = min(max(hue, 0), 1)
        self.saturation = min(max(saturation, 0), 1)
        self.value = min(max(value, 0), 1)
    }

    init(_ rgb: RGB) {
        let r = Double(rgb.red) / 255
        let g = Double(rgb.green) / 255
        let b = Double(rgb.blue) / 255
        let maximum = max(r, g, b)
        let minimum = min(r, g, b)
        let delta = maximum - minimum
        guard delta > 0 else {
            self.init(hue: 0, saturation: 0, value: maximum)
            return
        }

        var hue: Double
        switch maximum {
        case r: hue = (g - b) / delta
        case g: hue = 2 + (b - r) / delta
        default: hue = 4 + (r - g) / delta
        }
        hue /= 6
        if hue < 0 { hue += 1 }

        self.init(hue: hue, saturation: maximum > 0 ? delta / maximum : 0, value: maximum)
    }

    var rgb: RGB {
        let sector = hue * 6
        let index = Int(sector) % 6
        let fraction = sector - Double(Int(sector))

        let p = value * (1 - saturation)
        let q = value * (1 - saturation * fraction)
        let t = value * (1 - saturation * (1 - fraction))

        let (r, g, b): (Double, Double, Double)
        switch index {
        case 0: (r, g, b) = (value, t, p)
        case 1: (r, g, b) = (q, value, p)
        case 2: (r, g, b) = (p, value, t)
        case 3: (r, g, b) = (p, q, value)
        case 4: (r, g, b) = (t, p, value)
        default: (r, g, b) = (value, p, q)
        }

        func channel(_ component: Double) -> UInt8 {
            UInt8(min(max((component * 255).rounded(), 0), 255))
        }
        return RGB(red: channel(r), green: channel(g), blue: channel(b))
    }
}

extension RGB {
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6,
              text.allSatisfy({ Self.hexDigits.contains($0) }),
              let value = UInt32(text, radix: 16) else { return nil }
        self.init(red: UInt8((value >> 16) & 0xFF),
                  green: UInt8((value >> 8) & 0xFF),
                  blue: UInt8(value & 0xFF))
    }

    static func channel(_ text: String) -> UInt8? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.allSatisfy({ Self.decimalDigits.contains($0) }) else { return nil }
        return UInt8(trimmed)
    }

    private static let hexDigits = Set("0123456789abcdefABCDEF")
    private static let decimalDigits = Set("0123456789")

    var targetNormalized: RGB {
        guard saturation > 0 else { return RGB(red: 255, green: 255, blue: 255) }
        var normalized = RGB.black
        normalized.setColor(hue: hue, saturation: 1)
        return normalized
    }

    static let pickerPresets: [RGB] = [
        RGB(red: 255, green: 0, blue: 0),
        RGB(red: 255, green: 128, blue: 0),
        RGB(red: 255, green: 255, blue: 0),
        RGB(red: 0, green: 255, blue: 0),
        RGB(red: 0, green: 255, blue: 255),
        RGB(red: 0, green: 0, blue: 255),
        RGB(red: 255, green: 0, blue: 255),
        RGB(red: 255, green: 255, blue: 255),
    ]
}

enum ColorPair: Codable, Equatable, Sendable {
    case random
    case one(RGB)
    case two(RGB, RGB)

    var first: RGB? {
        switch self {
        case .random: return nil
        case .one(let color): return color
        case .two(let first, _): return first
        }
    }

    var second: RGB? {
        switch self {
        case .random, .one: return nil
        case .two(_, let second): return second
        }
    }

    func replacingFirst(with color: RGB) -> ColorPair {
        switch self {
        case .random, .one:
            return .one(color)
        case .two(_, let second):
            return .two(color, second)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case mode, first, second
    }

    private enum Mode: String, Codable {
        case random, one, two
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let mode = try container.decode(Mode.self, forKey: .mode)
        switch mode {
        case .random:
            self = .random
        case .one:
            self = .one(try container.decode(RGB.self, forKey: .first))
        case .two:
            self = .two(try container.decode(RGB.self, forKey: .first),
                        try container.decode(RGB.self, forKey: .second))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .random:
            try container.encode(Mode.random, forKey: .mode)
        case .one(let color):
            try container.encode(Mode.one, forKey: .mode)
            try container.encode(color, forKey: .first)
        case .two(let first, let second):
            try container.encode(Mode.two, forKey: .mode)
            try container.encode(first, forKey: .first)
            try container.encode(second, forKey: .second)
        }
    }
}

enum HorizontalDirection: UInt8, Codable, Sendable, CaseIterable {
    case left = 1
    case right = 2

    var deviceByte: UInt8 {
        switch self {
        case .left: return 2
        case .right: return 1
        }
    }
}

enum ReactiveDuration: UInt8, Codable, Sendable, CaseIterable {
    case short = 1
    case mediumShort = 2
    case medium = 3
    case long = 4
}

enum StarlightDuration: UInt8, Codable, Sendable, CaseIterable {
    case short = 1
    case medium = 2
    case long = 3
}

struct GradientStop: Codable, Equatable, Sendable {
    var position: Double
    var color: RGB

    init(position: Double, color: RGB) {
        self.position = min(max(position, 0), 1)
        self.color = color
    }

    private enum CodingKeys: String, CodingKey {
        case position, color
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(position: try container.decode(Double.self, forKey: .position),
                  color: try container.decode(RGB.self, forKey: .color))
    }
}

struct Gradient: Codable, Equatable, Sendable {
    var stops: [GradientStop]

    static let minStops = 2
    static let maxStops = 7

    init(stops: [GradientStop]) {
        self.stops = Gradient.clamped(stops)
    }

    func color(at p: Double) -> RGB {
        guard let first = stops.first, let last = stops.last else { return .black }
        if p <= first.position { return first.color }
        if p >= last.position { return last.color }
        for index in 0..<(stops.count - 1) {
            let lower = stops[index], upper = stops[index + 1]
            guard p >= lower.position, p <= upper.position else { continue }
            let span = upper.position - lower.position
            let weight = span > 0 ? (p - lower.position) / span : 0
            return Gradient.mixed(lower.color, upper.color, weight: weight)
        }
        return last.color
    }

    static func clamped(_ stops: [GradientStop]) -> [GradientStop] {
        var sorted = stops.sorted { $0.position < $1.position }
        if sorted.count > maxStops {
            sorted = Array(sorted.prefix(maxStops))
        }
        if sorted.isEmpty {
            return [GradientStop(position: 0, color: .black),
                    GradientStop(position: 1, color: .black)]
        }
        if sorted.count == 1 {
            let only = sorted[0]
            let partnerPosition: Double = only.position < 1 - only.position ? 1 : 0
            sorted.append(GradientStop(position: partnerPosition, color: only.color))
            sorted.sort { $0.position < $1.position }
        }
        return sorted
    }

    private static func mixed(_ a: RGB, _ b: RGB, weight: Double) -> RGB {
        func channel(_ x: UInt8, _ y: UInt8) -> UInt8 {
            let value = Double(x) + (Double(y) - Double(x)) * weight
            return UInt8(min(max(value.rounded(), 0), 255))
        }
        return RGB(red: channel(a.red, b.red),
                   green: channel(a.green, b.green),
                   blue: channel(a.blue, b.blue))
    }

    private enum CodingKeys: String, CodingKey {
        case stops
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(stops: try container.decode([GradientStop].self, forKey: .stops))
    }

    static let patterns: [Gradient] = [
        Gradient(stops: [
            GradientStop(position: 0, color: RGB(red: 255, green: 0, blue: 0)),
            GradientStop(position: 0.26, color: RGB(red: 255, green: 243, blue: 0)),
            GradientStop(position: 0.42, color: RGB(red: 54, green: 255, blue: 72)),
            GradientStop(position: 0.55, color: RGB(red: 98, green: 241, blue: 255)),
            GradientStop(position: 0.68, color: RGB(red: 0, green: 12, blue: 255)),
            GradientStop(position: 0.81, color: RGB(red: 128, green: 0, blue: 255)),
            GradientStop(position: 1, color: RGB(red: 255, green: 0, blue: 0)),
        ]),
        Gradient(stops: [
            GradientStop(position: 0, color: .black),
            GradientStop(position: 0.25, color: RGB(red: 255, green: 255, blue: 0)),
            GradientStop(position: 0.5, color: .black),
            GradientStop(position: 0.75, color: RGB(red: 0, green: 255, blue: 0)),
            GradientStop(position: 1, color: .black),
        ]),
        Gradient(stops: [
            GradientStop(position: 0, color: .black),
            GradientStop(position: 0.5, color: RGB(red: 0, green: 255, blue: 0)),
            GradientStop(position: 1, color: .black),
        ]),
        Gradient(stops: [
            GradientStop(position: 0, color: RGB(red: 255, green: 0, blue: 0)),
            GradientStop(position: 1, color: RGB(red: 255, green: 255, blue: 0)),
        ]),
        Gradient(stops: [
            GradientStop(position: 0, color: RGB(red: 0, green: 255, blue: 0)),
            GradientStop(position: 1, color: RGB(red: 0, green: 255, blue: 0)),
        ]),
    ]
}

struct EffectCenter: Codable, Equatable, Sendable {
    var column: Double
    var row: Double

    static let standard = EffectCenter(column: 4, row: 3)

    static let coordinateLimit: Double = 128

    init(column: Double, row: Double) {
        self.column = EffectCenter.clampCoordinate(column)
        self.row = EffectCenter.clampCoordinate(row)
    }

    static func clampCoordinate(_ value: Double) -> Double {
        guard !value.isNaN else { return 0 }
        return min(max(value, -coordinateLimit), coordinateLimit)
    }

    private enum CodingKeys: String, CodingKey {
        case column, row
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(column: try container.decode(Double.self, forKey: .column),
                  row: try container.decode(Double.self, forKey: .row))
    }
}

struct WheelSettings: Codable, Equatable, Sendable {
    var speed: Int
    var gradient: Gradient
    var customGradient: Gradient?
    var counterclockwise: Bool
    var center: EffectCenter

    static let `default` = WheelSettings(
        speed: Timings.Wheel.speedDefault,
        gradient: Gradient.patterns[0],
        customGradient: nil,
        counterclockwise: false,
        center: .standard)

    init(speed: Int, gradient: Gradient, customGradient: Gradient? = nil,
         counterclockwise: Bool, center: EffectCenter) {
        self.speed = WheelSettings.clampSpeed(speed)
        self.gradient = gradient
        self.customGradient = customGradient
        self.counterclockwise = counterclockwise
        self.center = center
    }

    static func clampSpeed(_ value: Int) -> Int {
        min(max(value, Timings.Wheel.speedFastest), Timings.Wheel.speedSlowest)
    }

    private enum CodingKeys: String, CodingKey {
        case speed, gradient, customGradient, counterclockwise, center
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            speed: try container.decodeIfPresent(Int.self, forKey: .speed)
                ?? WheelSettings.default.speed,
            gradient: try container.decodeIfPresent(Gradient.self, forKey: .gradient)
                ?? Gradient.patterns[0],
            customGradient: try container.decodeIfPresent(Gradient.self, forKey: .customGradient),
            counterclockwise: try container.decodeIfPresent(Bool.self, forKey: .counterclockwise)
                ?? false,
            center: try container.decodeIfPresent(EffectCenter.self, forKey: .center)
                ?? .standard)
    }
}

struct TidalSettings: Codable, Equatable, Sendable {
    var speed: Int
    var colors: ColorPair
    var inward: Bool
    var center: EffectCenter

    static let defaultSecond = RGB(red: 0, green: 0, blue: 255)

    static let `default` = TidalSettings(
        speed: Timings.Tidal.speedDefault,
        colors: .two(RGB(red: 0, green: 255, blue: 0), defaultSecond),
        inward: false,
        center: .standard)

    init(speed: Int, colors: ColorPair, inward: Bool, center: EffectCenter) {
        self.speed = TidalSettings.clampSpeed(speed)
        self.colors = TidalSettings.normalize(colors)
        self.inward = inward
        self.center = center
    }

    static func normalize(_ colors: ColorPair) -> ColorPair {
        switch colors {
        case .random: return .random
        case .two: return colors
        case .one(let color): return .two(color, defaultSecond)
        }
    }

    static func clampSpeed(_ value: Int) -> Int {
        min(max(value, Timings.Tidal.speedFastest), Timings.Tidal.speedSlowest)
    }

    private enum CodingKeys: String, CodingKey {
        case speed, colors, inward, center
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            speed: try container.decodeIfPresent(Int.self, forKey: .speed)
                ?? TidalSettings.default.speed,
            colors: try container.decodeIfPresent(ColorPair.self, forKey: .colors)
                ?? TidalSettings.default.colors,
            inward: try container.decodeIfPresent(Bool.self, forKey: .inward) ?? false,
            center: try container.decodeIfPresent(EffectCenter.self, forKey: .center)
                ?? .standard)
    }
}

struct Wave2Settings: Codable, Equatable, Sendable {
    var gradient: Gradient
    var customGradient: Gradient?
    var speed: Int
    var pauseSeconds: Int
    var width: Int
    var split: Bool
    var angle: Int

    static let `default` = Wave2Settings(
        gradient: Gradient.patterns[0],
        customGradient: nil,
        speed: Timings.Wave2.speedDefault,
        pauseSeconds: Timings.Wave2.pauseDefault,
        width: Timings.Wave2.widthDefault,
        split: false,
        angle: Timings.Wave2.angleDefault)

    init(gradient: Gradient, customGradient: Gradient? = nil, speed: Int,
         pauseSeconds: Int, width: Int, split: Bool, angle: Int) {
        self.gradient = gradient
        self.customGradient = customGradient
        self.speed = Wave2Settings.clampSpeed(speed)
        self.pauseSeconds = Wave2Settings.clampPause(pauseSeconds)
        self.width = Wave2Settings.clampWidth(width)
        self.split = split
        self.angle = Wave2Settings.normalizeAngle(angle)
    }

    static func clampSpeed(_ value: Int) -> Int {
        min(max(value, Timings.Wave2.speedFastest), Timings.Wave2.speedSlowest)
    }

    static func clampPause(_ value: Int) -> Int {
        min(max(value, Timings.Wave2.pauseFastest), Timings.Wave2.pauseSlowest)
    }

    static func clampWidth(_ value: Int) -> Int {
        min(max(value, Timings.Wave2.widthNarrowest), Timings.Wave2.widthWidest)
    }

    static func normalizeAngle(_ value: Int) -> Int {
        let modulus = 360
        return ((value % modulus) + modulus) % modulus
    }

    private enum CodingKeys: String, CodingKey {
        case gradient, customGradient, speed, pauseSeconds, width, split, angle
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            gradient: try container.decodeIfPresent(Gradient.self, forKey: .gradient)
                ?? Gradient.patterns[0],
            customGradient: try container.decodeIfPresent(Gradient.self, forKey: .customGradient),
            speed: try container.decodeIfPresent(Int.self, forKey: .speed)
                ?? Wave2Settings.default.speed,
            pauseSeconds: try container.decodeIfPresent(Int.self, forKey: .pauseSeconds)
                ?? Wave2Settings.default.pauseSeconds,
            width: try container.decodeIfPresent(Int.self, forKey: .width)
                ?? Wave2Settings.default.width,
            split: try container.decodeIfPresent(Bool.self, forKey: .split) ?? false,
            angle: try container.decodeIfPresent(Int.self, forKey: .angle)
                ?? Wave2Settings.default.angle)
    }
}

struct FireSettings: Codable, Equatable, Sendable {
    var stepInterval: TimeInterval
    var cold: RGB
    var hot: RGB
    var intensity: Double

    static let defaultCold = RGB(red: 255, green: 128, blue: 0)
    static let defaultHot = RGB(red: 255, green: 0, blue: 0)

    static let legacyCold = RGB(red: 255, green: 0, blue: 0)
    static let legacyHot = RGB(red: 255, green: 255, blue: 0)

    static let `default` = FireSettings(stepInterval: Timings.fireStepInterval,
                                        cold: defaultCold,
                                        hot: defaultHot)

    init(stepInterval: TimeInterval, cold: RGB, hot: RGB, intensity: Double = 0) {
        self.stepInterval = FireSettings.clampStepInterval(stepInterval)
        self.cold = cold
        self.hot = hot
        self.intensity = FireSettings.clampIntensity(intensity)
    }

    private enum CodingKeys: String, CodingKey {
        case stepInterval, cold, hot, intensity
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            stepInterval: try container.decodeIfPresent(TimeInterval.self, forKey: .stepInterval)
                ?? FireSettings.default.stepInterval,
            cold: try container.decodeIfPresent(RGB.self, forKey: .cold)
                ?? FireSettings.default.cold,
            hot: try container.decodeIfPresent(RGB.self, forKey: .hot)
                ?? FireSettings.default.hot,
            intensity: try container.decodeIfPresent(Double.self, forKey: .intensity) ?? 0)
    }

    static func clampStepInterval(_ value: TimeInterval) -> TimeInterval {
        guard !value.isNaN else { return Timings.fireStepInterval }
        let clamped = min(max(value, Timings.fireStepIntervalFastest),
                          Timings.fireStepIntervalSlowest)
        let millisecondsPerSecond: TimeInterval = 1000
        return (clamped * millisecondsPerSecond).rounded() / millisecondsPerSecond
    }

    static func clampIntensity(_ value: Double) -> Double {
        guard !value.isNaN else { return 0 }
        let clamped = min(max(value, 0), 1)
        let hundredthsPerUnit: Double = 100
        return (clamped * hundredthsPerUnit).rounded() / hundredthsPerUnit
    }

    static func stepInterval(forSliderPosition position: Double) -> TimeInterval {
        let position = min(max(position, 0), 1)
        let fastest = Timings.fireStepIntervalFastest
        let slowest = Timings.fireStepIntervalSlowest
        return clampStepInterval(slowest * pow(fastest / slowest, position))
    }

    static func sliderPosition(forStepInterval interval: TimeInterval) -> Double {
        let fastest = Timings.fireStepIntervalFastest
        let slowest = Timings.fireStepIntervalSlowest
        guard !interval.isNaN else { return 0 }
        let clamped = min(max(interval, fastest), slowest)
        return log(clamped / slowest) / log(fastest / slowest)
    }
}

extension Gradient {
    func addingStop(at position: Double) -> (gradient: Gradient, index: Int)? {
        guard stops.count < Gradient.maxStops else { return nil }
        let clamped = min(max(position, 0), 1)
        let stop = GradientStop(position: clamped, color: color(at: clamped))
        let result = Gradient(stops: stops + [stop])
        guard let index = result.stops.firstIndex(of: stop) else { return nil }
        return (result, index)
    }

    func removingStop(at index: Int) -> Gradient? {
        guard stops.count > Gradient.minStops, stops.indices.contains(index) else { return nil }
        var result = stops
        result.remove(at: index)
        return Gradient(stops: result)
    }

    func movingStop(at index: Int, to position: Double) -> (gradient: Gradient, index: Int) {
        guard stops.indices.contains(index) else { return (self, index) }
        let clamped = min(max(position, 0), 1)
        let moved = GradientStop(position: clamped, color: stops[index].color)
        var result = stops
        result[index] = moved
        let gradient = Gradient(stops: result)
        let newIndex = gradient.stops.firstIndex(of: moved) ?? index
        return (gradient, newIndex)
    }

    func settingColor(_ color: RGB, ofStopAt index: Int) -> Gradient {
        guard stops.indices.contains(index) else { return self }
        var result = stops
        result[index].color = color
        return Gradient(stops: result)
    }
}

extension WheelSettings {
    func withEditedGradient(_ g: Gradient) -> WheelSettings {
        WheelSettings(speed: speed, gradient: g, customGradient: g,
                      counterclockwise: counterclockwise, center: center)
    }
}
