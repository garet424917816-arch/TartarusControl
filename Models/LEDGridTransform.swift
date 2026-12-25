import CoreGraphics
import Foundation

struct LEDGridTransform: Equatable, Sendable {
    static let excludedFromFit: Set<String> = ["wheel", "20"]

    private let a: Double
    private let b: Double
    private let c: Double
    private let d: Double
    private let e: Double
    private let f: Double

    init?(map: DeviceMap) {
        guard let leds = map.leds else { return nil }
        let regions = map.regionByName

        var xs: [Double] = []
        var ys: [Double] = []
        var columns: [Double] = []
        var rows: [Double] = []
        for led in leds where !Self.excludedFromFit.contains(led.name) {
            guard let region = regions[led.name] else { continue }
            let box = region.outline.boundingBoxOfPath
            xs.append(Double(box.midX))
            ys.append(Double(box.midY))
            columns.append(Double(led.column))
            rows.append(Double(led.row))
        }
        guard xs.count >= 3 else { return nil }

        let n = Double(xs.count)
        let meanX = xs.reduce(0) { $0 + $1 } / n
        let meanY = ys.reduce(0) { $0 + $1 } / n
        let meanColumn = columns.reduce(0) { $0 + $1 } / n
        let meanRow = rows.reduce(0) { $0 + $1 } / n

        var sxx: Double = 0
        var sxy: Double = 0
        var syy: Double = 0
        var sxc: Double = 0
        var syc: Double = 0
        var sxr: Double = 0
        var syr: Double = 0
        for i in 0..<xs.count {
            let dx = xs[i] - meanX
            let dy = ys[i] - meanY
            sxx += dx * dx
            sxy += dx * dy
            syy += dy * dy
            sxc += dx * columns[i]
            syc += dy * columns[i]
            sxr += dx * rows[i]
            syr += dy * rows[i]
        }

        let det = sxx * syy - sxy * sxy
        guard abs(det) > Double.ulpOfOne * (sxx * syy) else { return nil }

        let invSxx = syy / det
        let invSxy = -sxy / det
        let invSyy = sxx / det

        let aValue = invSxx * sxc + invSxy * syc
        let bValue = invSxy * sxc + invSyy * syc
        let dValue = invSxx * sxr + invSxy * syr
        let eValue = invSxy * sxr + invSyy * syr

        let cValue = meanColumn - aValue * meanX - bValue * meanY
        let fValue = meanRow - dValue * meanX - eValue * meanY

        guard abs(aValue * eValue - bValue * dValue) > Double.ulpOfOne else { return nil }

        a = aValue
        b = bValue
        c = cValue
        d = dValue
        e = eValue
        f = fValue
    }

    func center(forLayoutPoint point: CGPoint) -> EffectCenter {
        let x = Double(point.x)
        let y = Double(point.y)
        return EffectCenter(column: a * x + b * y + c,
                            row: d * x + e * y + f)
    }

    func layoutPoint(for center: EffectCenter) -> CGPoint {
        let det = a * e - b * d
        let u = center.column - c
        let v = center.row - f
        return CGPoint(x: (e * u - b * v) / det,
                       y: (a * v - d * u) / det)
    }
}
