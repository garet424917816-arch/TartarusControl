import Foundation
import SwiftUI

@MainActor
final class LightingPreviewModel: ObservableObject {
    @Published private(set) var ledColors: [String: Color]?

    private(set) var ledRGB: [String: RGB]?

    @Published private(set) var status: Status = .unavailable

    enum Status: Equatable {
        case exact
        case approximate
        case unavailable
    }

    private let seed: UInt64
    private var leds: [DeviceMap.LED] = []
    private var lighting: Profile.Lighting?

    var isFire: Bool {
        if case .fire = lighting?.effect { return true }
        return false
    }

    private var hostFrame: Frame?
    private var startUptime: TimeInterval = 0
    private var timer: Timer?

    private var running = false

    private var hostVisible = false

    init(seed: UInt64) {
        self.seed = seed
    }

    func start(lighting: Profile.Lighting?, leds: [DeviceMap.LED], hostVisible: Bool) {
        self.leds = leds
        self.lighting = lighting
        self.hostVisible = hostVisible
        running = true
        startUptime = ProcessInfo.processInfo.systemUptime
        refresh()
    }

    func update(lighting: Profile.Lighting?) {
        guard running else { return }
        self.lighting = lighting
        refresh()
    }

    func update(sentFrame: Frame?) {
        hostFrame = sentFrame
        guard running, hostVisible, lighting?.isHostRendered == true else { return }
        refresh()
    }

    func setHostVisible(_ visible: Bool) {
        guard running, visible != hostVisible else { return }
        hostVisible = visible
        if visible {
            refresh()
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    func stop() {
        running = false
        hostVisible = false
        hostFrame = nil
        timer?.invalidate()
        timer = nil
        ledRGB = nil
        ledColors = nil
        status = .unavailable
    }

    var hasLiveTimer: Bool { timer != nil }

    private func refresh() {
        recomputeFrame()
        updateTimer()
    }

    private func updateTimer() {
        let animated = lighting.map {
            !$0.isHostRendered && DeviceEffectSimulator.isAnimated($0.effect)
        } ?? false
        guard running, hostVisible, animated else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        timer = makePreviewTimer()
    }

    private func recomputeFrame() {
        guard let lighting, !leds.isEmpty else {
            ledRGB = nil
            ledColors = nil
            status = .unavailable
            return
        }

        if lighting.isHostRendered {
            guard let frame = hostFrame else {
                ledRGB = nil
                ledColors = nil
                status = .unavailable
                return
            }
            apply(frame: frame, lighting: lighting, approximate: false)
            return
        }

        let time = ProcessInfo.processInfo.systemUptime - startUptime
        guard let frame = DeviceEffectSimulator.frame(at: time, effect: lighting.effect,
                                                      seed: seed, leds: leds) else {
            ledRGB = nil
            ledColors = nil
            status = .unavailable
            return
        }
        apply(frame: frame, lighting: lighting,
              approximate: DeviceEffectSimulator.isApproximate(lighting.effect))
    }

    private func apply(frame: Frame, lighting: Profile.Lighting, approximate: Bool) {
        let lit = DeviceEffectSimulator.applyingBrightness(frame, of: lighting)
        var colors: [String: Color] = [:]
        var channels: [String: RGB] = [:]
        for led in leds {
            guard led.row >= 0, led.row < Frame.rows,
                  led.column >= 0, led.column < Frame.columns else { continue }
            let color = lit[led.row, led.column]
            channels[led.name] = color
            colors[led.name] = Color(.sRGB,
                                     red: Double(color.red) / 255,
                                     green: Double(color.green) / 255,
                                     blue: Double(color.blue) / 255)
        }
        ledRGB = channels
        ledColors = colors
        let newStatus: Status = approximate ? .approximate : .exact
        if status != newStatus {
            status = newStatus
        }
    }

    private nonisolated func makePreviewTimer() -> Timer {
        CommonModeTimer.scheduleOnMain(interval: Timings.previewFrameInterval) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recomputeFrame()
            }
        }
    }

    isolated deinit {
        timer?.invalidate()
        timer = nil
    }
}
