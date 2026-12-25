import Foundation

enum SliderScale {
    static func fraction(_ value: Double, in range: ClosedRange<Double>) -> Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    static func value(atX x: Double, width: Double,
                      in range: ClosedRange<Double>, step: Double?) -> Double {
        guard width > 0 else { return range.lowerBound }
        let fraction = min(max(x / width, 0), 1)
        let span = range.upperBound - range.lowerBound
        if let step, step > 0 {
            let steps = ((span * fraction) / step).rounded()
            let value = range.lowerBound + steps * step
            return min(max(value, range.lowerBound), range.upperBound)
        }
        return min(max(range.lowerBound + span * fraction,
                       range.lowerBound), range.upperBound)
    }
}
