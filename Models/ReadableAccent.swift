import Foundation

enum ReadableAccent {
    static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let first = luminance(a)
        let second = luminance(b)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    static func ink(_ color: RGB, on background: RGB,
                    minimum: Double = 4.5) -> RGB {
        if contrast(color, background) >= minimum { return color }
        for step in 1...50 {
            let t = Double(step) / 50
            let mixed = RGB(red: blend(color.red, t),
                            green: blend(color.green, t),
                            blue: blend(color.blue, t))
            if contrast(mixed, background) >= minimum { return mixed }
        }
        return RGB(red: 255, green: 255, blue: 255)
    }

    private static func blend(_ channel: UInt8, _ t: Double) -> UInt8 {
        let value = Double(channel) + (255 - Double(channel)) * t
        return UInt8(min(255, max(0, value.rounded())))
    }

    private static func luminance(_ color: RGB) -> Double {
        0.2126 * linear(color.red)
            + 0.7152 * linear(color.green)
            + 0.0722 * linear(color.blue)
    }

    private static func linear(_ channel: UInt8) -> Double {
        let s = Double(channel) / 255
        return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
    }
}
