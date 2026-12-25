import CoreGraphics
import Foundation

enum WindowCoverage {
    struct Window: Equatable {
        var bounds: CGRect
        var layer: Int
        var alpha: Double
        var ownerPID: pid_t
    }

    static let opaqueAlpha: Double = 0.99

    static func isFullyCovered(_ target: CGRect, by above: [Window], ownPID: pid_t) -> Bool {
        guard !target.isEmpty, target.width > 0, target.height > 0 else { return false }

        let covering = above.filter {
            $0.layer == 0 && $0.alpha >= opaqueAlpha && $0.ownerPID != ownPID
        }
        guard !covering.isEmpty else { return false }

        var xs: Set<CGFloat> = [target.minX, target.maxX]
        var ys: Set<CGFloat> = [target.minY, target.maxY]
        for window in covering {
            xs.insert(min(max(window.bounds.minX, target.minX), target.maxX))
            xs.insert(min(max(window.bounds.maxX, target.minX), target.maxX))
            ys.insert(min(max(window.bounds.minY, target.minY), target.maxY))
            ys.insert(min(max(window.bounds.maxY, target.minY), target.maxY))
        }
        let columns = xs.sorted()
        let rows = ys.sorted()

        for column in 0..<max(columns.count - 1, 0) {
            let midX = (columns[column] + columns[column + 1]) / 2
            for row in 0..<max(rows.count - 1, 0) {
                let midY = (rows[row] + rows[row + 1]) / 2
                let covered = covering.contains {
                    $0.bounds.contains(CGPoint(x: midX, y: midY))
                }
                if !covered { return false }
            }
        }
        return true
    }
}

extension WindowCoverage {
    static func coveredByOthers(windowNumber: Int, ownPID: pid_t) -> Bool {
        guard windowNumber > 0 else { return false }
        guard let target = bounds(ofWindow: windowNumber) else { return false }
        return isFullyCovered(target, by: windowsAbove(windowNumber), ownPID: ownPID)
    }

    private static func bounds(ofWindow windowNumber: Int) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionIncludingWindow], CGWindowID(windowNumber)
        ) as? [[String: Any]] else { return nil }
        for info in list {
            guard (info[kCGWindowNumber as String] as? Int) == windowNumber,
                  let bounds = rect(from: info) else { continue }
            return bounds
        }
        return nil
    }

    private static func windowsAbove(_ windowNumber: Int) -> [Window] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenAboveWindow], CGWindowID(windowNumber)
        ) as? [[String: Any]] else { return [] }
        return list.compactMap(window(from:))
    }

    private static func window(from info: [String: Any]) -> Window? {
        guard let bounds = rect(from: info) else { return nil }
        return Window(
            bounds: bounds,
            layer: info[kCGWindowLayer as String] as? Int ?? 0,
            alpha: info[kCGWindowAlpha as String] as? Double ?? 1,
            ownerPID: pid_t(info[kCGWindowOwnerPID as String] as? Int ?? 0)
        )
    }

    private static func rect(from info: [String: Any]) -> CGRect? {
        guard let dict = info[kCGWindowBounds as String] as? [String: Any] else { return nil }
        return CGRect(dictionaryRepresentation: dict as CFDictionary)
    }
}
