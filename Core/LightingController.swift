import Foundation

@MainActor
final class LightingController: ObservableObject {
    @Published private(set) var lastError: String?

    @Published private(set) var lastApplied: Profile.Lighting?

    @Published private(set) var sentFrame: Frame?

    private(set) var policyOutput: LightingPolicyOutput = .profileEffect

    private var desiredLighting: Profile.Lighting?

    var leds: [DeviceMap.LED] = []

    nonisolated let keyPresses = KeyPressRelay()

    var keyReactionGeometry: KeyReactionGeometry = .empty

    private let transport: any LightingTransport

    private let frameTransport: any LightingTransport

    private var lastOpenFailure: String?

    private var pendingApply: DispatchWorkItem?

    private var profileEffectRetry: DispatchWorkItem?

    private var frameHandle: (any LightingHandle)?

    private var renderer: LightingRenderer?

    private var didShutDown = false

    #if DEBUG
    private var fireStopWorkItem: DispatchWorkItem?
    #endif

    init(transport: any LightingTransport, frameTransport: any LightingTransport) {
        self.transport = transport
        self.frameTransport = frameTransport
    }

    convenience init(vendorID: Int = RazerProtocol.vendorID,
                     productID: Int = RazerProtocol.productID) {
        self.init(transport: USBLightingTransport(vendorID: vendorID,
                                                  productID: productID),
                  frameTransport: USBLightingTransport(vendorID: vendorID,
                                                       productID: productID))
    }

    var isRendererRunning: Bool { renderer?.isRunning ?? false }

    func haltRenderer(sendingFallback: Bool) {
        haltRenderer(sendingFallback: sendingFallback, clearingFrame: true)
    }

    private func haltRenderer(sendingFallback: Bool, clearingFrame: Bool) {
        profileEffectRetry?.cancel()
        profileEffectRetry = nil
        #if DEBUG
        fireStopWorkItem?.cancel()
        fireStopWorkItem = nil
        #endif
        let wasDrawing = renderer?.isRunning ?? false
        renderer?.stop()
        renderer = nil
        if clearingFrame {
            sentFrame = nil
        }
        closeFrameDeviceIfNeeded()

        if sendingFallback, wasDrawing, let lighting = lastApplied {
            withDevice { device in
                _ = sendCleanLighting(lighting, to: device)
            }
        }
    }

    func resumeRenderer() {
        guard !didShutDown else { return }
        guard policyOutput != .off else { return }

        if let desired = desiredLighting, desired != lastApplied {
            pendingApply?.cancel()
            _ = applyNow(desired)
            return
        }

        guard let lighting = lastApplied, lighting.isHostRendered else { return }
        let reaction = lighting.activeKeyReaction
        let relay = reaction == nil ? nil : keyPresses
        guard let effect = Self.renderEffect(for: lighting, seed: Self.clockSeed(),
                                             geometry: keyReactionGeometry, leds: leds,
                                             relay: relay)
        else { return }
        guard !(renderer?.isRunning ?? false) else { return }
        startRenderer(effect: effect, fallback: lighting, relay: relay)
    }

    nonisolated static func hostEffect(for effect: Profile.Lighting.Effect,
                                       seed: UInt64) -> (any HostEffect)? {
        switch effect {
        case .fire(let settings): return Fire(seed: seed, settings: settings)
        case .wheel(let settings): return Wheel(settings: settings)
        case .tidal(let settings): return Tidal(seed: seed, settings: settings)
        case .wave2(let settings): return Wave2(settings: settings)
        case .off, .staticColor, .breathing, .spectrum, .wave, .reactive,
             .starlight, .customFrame:
            return nil
        }
    }

    nonisolated static func renderEffect(for lighting: Profile.Lighting,
                                         seed: UInt64,
                                         geometry: KeyReactionGeometry,
                                         leds: [DeviceMap.LED],
                                         relay: KeyPressRelay?) -> (any HostEffect)? {
        let reaction = lighting.activeKeyReaction
        let base: any HostEffect
        if let host = hostEffect(for: lighting.effect, seed: seed) {
            base = host
        } else if reaction != nil {
            base = SimulatedEffect(effect: lighting.effect, seed: seed, leds: leds)
        } else {
            return nil
        }
        guard let reaction else { return base }
        return KeyReactionEffect(base: base, settings: reaction, geometry: geometry,
                                 seed: seed, relay: relay)
    }

    func shutDown() {
        didShutDown = true
        #if DEBUG
        fireStopWorkItem?.cancel()
        fireStopWorkItem = nil
        #endif
        profileEffectRetry?.cancel()
        profileEffectRetry = nil
        haltRenderer(sendingFallback: true)
        if policyOutput == .off, let lighting = desiredLighting {
            withDevice { device in
                _ = send(RazerLighting.setBrightness(lighting.brightnessEnabled
                                                     ? lighting.brightness : 0),
                         to: device)
                _ = sendCleanLighting(lighting, to: device)
            }
        }
    }

    #if DEBUG
    func playFireForTesting() {
        guard !didShutDown else { return }
        guard policyOutput != .off else { return }
        haltRenderer(sendingFallback: false)

        DiagnosticLog.write("Fire (debug-пункт): кадри через USB-транспорт",
                            to: .engine)

        startRenderer(effect: Fire(seed: Self.clockSeed()), fallback: lastApplied)

        let stopItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.fireStopWorkItem = nil
            self.haltRenderer(sendingFallback: false)
            if let lighting = self.lastApplied {
                _ = self.applyNow(lighting)
            }
        }
        fireStopWorkItem = stopItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Timings.debugHostEffectDuration,
                                      execute: stopItem)
    }
    #endif

    @discardableResult
    private func startRenderer(effect: any HostEffect,
                               fallback: Profile.Lighting?,
                               relay: KeyPressRelay? = nil) -> Bool {
        let handle: any LightingHandle
        if let frameHandle {
            handle = frameHandle
        } else {
            switch frameTransport.openCommandInterface() {
            case .success(let found):
                frameHandle = found
                handle = found
            case .failure(let error):
                lastError = error.message
                DiagnosticLog.write("renderer: USB недоступний (\(error.message)) - хост-ефект не стартує",
                                    to: .engine)
                if let lighting = fallback {
                    withDevice { device in
                        _ = sendCleanLighting(lighting, to: device)
                    }
                }
                return false
            }
        }

        let sink = frameTransport.frameSink(for: handle) { line in
            DiagnosticLog.write("renderer: кадр не доставлено (\(line))",
                                to: .engine)
        }

        DiagnosticLog.write("renderer: кадри через \(handle)", to: .engine)

        let renderer = LightingRenderer()
        self.renderer = renderer
        renderer.start(effect: effect, sink: sink, onFrame: makeFrameCallback(renderer: renderer),
                       relay: relay)
        return true
    }

    @discardableResult
    private func sendCleanLighting(_ lighting: Profile.Lighting,
                                   to handle: any LightingHandle) -> Bool {
        if let report = Self.fallbackReport(for: lighting) {
            return send(report, to: handle)
        }
        if case .customFrame(let keyColors) = lighting.effect {
            return sendFrame(Frame(keyColors: keyColors, leds: leds), to: handle)
        }
        return false
    }

    private func closeFrameDeviceIfNeeded() {
        guard let frameHandle else { return }
        frameTransport.close(frameHandle)
        self.frameHandle = nil
    }

    private static func clockSeed() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds
    }

    private nonisolated func makeFrameCallback(renderer: LightingRenderer) -> @Sendable (Frame) -> Void {
        { [weak self, weak renderer] frame in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let renderer, self.renderer === renderer else { return }
                    self.sentFrame = frame
                }
            }
        }
    }

    func apply(_ lighting: Profile.Lighting) {
        desiredLighting = lighting
        pendingApply?.cancel()
        let work = DispatchWorkItem { [weak self] in _ = self?.applyNow(lighting) }
        pendingApply = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Timings.lightingCoalesce, execute: work)
    }

    @discardableResult
    func setPolicyOutput(_ output: LightingPolicyOutput) -> Bool {
        guard !didShutDown else { return false }
        guard output != policyOutput else { return false }

        profileEffectRetry?.cancel()
        profileEffectRetry = nil
        policyOutput = output
        switch output {
        case .off:
            pendingApply?.cancel()
            haltRenderer(sendingFallback: false)
            var delivered = false
            withDevice { device in
                delivered = send(RazerLighting.off(storage: RazerLighting.noStore), to: device)
            }
            return delivered
        case .profileEffect:
            pendingApply?.cancel()
            guard let lighting = desiredLighting ?? lastApplied else { return false }
            if applyNow(lighting) {
                return true
            }
            scheduleProfileEffectRetry(lighting)
            return false
        }
    }

    private func scheduleProfileEffectRetry(_ lighting: Profile.Lighting) {
        profileEffectRetry?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.profileEffectRetry = nil
            guard self.policyOutput == .profileEffect else { return }
            if !self.applyNow(lighting) {
                DiagnosticLog.write("підсвітка: повторне ввімкнення не дійшло до пристрою",
                                    to: .engine)
            }
        }
        profileEffectRetry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Timings.deviceSettleDelay,
                                      execute: work)
    }

    nonisolated static func deviceReport(for lighting: Profile.Lighting) -> [UInt8]? {
        switch lighting.effect {
        case .off:
            return RazerLighting.off()
        case .staticColor(let color):
            return RazerLighting.staticColor(red: color.red, green: color.green, blue: color.blue)
        case .breathing(let colors):
            switch colors {
            case .random:
                return RazerLighting.breathingRandom()
            case .one(let color):
                return RazerLighting.breathing(red: color.red, green: color.green, blue: color.blue)
            case .two(let first, let second):
                return RazerLighting.breathingDual(first: (first.red, first.green, first.blue),
                                                   second: (second.red, second.green, second.blue))
            }
        case .spectrum:
            return RazerLighting.spectrum()
        case .wave(let direction, let speed):
            return RazerLighting.wave(direction: direction.deviceByte, speed: speed)
        case .reactive(let color, let duration):
            return RazerLighting.reactive(speed: duration.rawValue,
                                          red: color.red, green: color.green, blue: color.blue)
        case .starlight(let colors, let duration):
            let list: [(r: UInt8, g: UInt8, b: UInt8)]
            switch colors {
            case .random:
                list = []
            case .one(let color):
                list = [(color.red, color.green, color.blue)]
            case .two(let first, let second):
                list = [(first.red, first.green, first.blue), (second.red, second.green, second.blue)]
            }
            return RazerLighting.starlight(speed: duration.rawValue, colors: list)
        case .customFrame, .fire, .wheel, .tidal, .wave2:
            return nil
        }
    }

    nonisolated static func fallbackReport(for lighting: Profile.Lighting) -> [UInt8]? {
        switch lighting.effect {
        case .off, .staticColor, .breathing, .spectrum, .wave, .reactive, .starlight:
            return deviceReport(for: lighting)
        case .wave2(let settings):
            var wave = lighting
            wave.effect = .wave(direction: Self.wave2FallbackDirection(settings.angle),
                                speed: Self.wave2FallbackSpeed(settings.speed))
            return fallbackReport(for: wave)
        case .fire, .wheel, .tidal:
            guard let color = lighting.effect.primaryColor else { return RazerLighting.spectrum() }
            return RazerLighting.staticColor(red: color.red, green: color.green, blue: color.blue)
        case .customFrame:
            return nil
        }
    }

    nonisolated static func wave2FallbackDirection(_ angle: Int) -> HorizontalDirection {
        if angle == 0 || angle == 180 { return Timings.Wave2.fallbackDirectionWhenVertical }
        return sin(Double(angle) * Double.pi / 180) > 0 ? .right : .left
    }

    nonisolated static func wave2FallbackSpeed(_ speed: Int) -> UInt8 {
        let rate = Wave2.rate(speed: speed)
        guard rate > 0 else { return 0xFF }
        let raw = (1 / (rate * Timings.Wave2.factorySecondsPerSpeedStep)).rounded()
        let clamped = min(max(raw, Double(0x10)), Double(0xFF))
        return UInt8(clamped)
    }

    func applyFrame(_ frame: Frame) {
        guard policyOutput != .off else { return }
        haltRenderer(sendingFallback: false)
        withDevice { device in
            _ = sendFrame(frame, to: device)
        }
    }

    private func sendFrame(_ frame: Frame, to handle: any LightingHandle) -> Bool {
        guard send(RazerLighting.customFrameMode(), to: handle) else { return false }
        for report in RazerLighting.frameReports(frame) {
            guard send(report, to: handle) else { return false }
        }
        return true
    }

    @discardableResult
    private func applyNow(_ lighting: Profile.Lighting) -> Bool {
        if policyOutput == .off {
            haltRenderer(sendingFallback: false)
            var delivered = false
            withDevice { device in
                delivered = send(RazerLighting.off(storage: RazerLighting.noStore), to: device)
            }
            return delivered
        }

        haltRenderer(sendingFallback: false, clearingFrame: false)
        defer {
            if !(renderer?.isRunning ?? false) {
                sentFrame = nil
            }
        }

        var delivered = false
        let deliver: (any LightingHandle) -> Void = { [self] device in
            guard send(RazerLighting.setBrightness(lighting.brightnessEnabled
                                                   ? lighting.brightness : 0),
                       to: device) else { return }

            if lighting.activeKeyReaction == nil {
                switch lighting.effect {
                case .off, .staticColor, .breathing, .spectrum, .wave, .reactive, .starlight:
                    guard let report = Self.deviceReport(for: lighting) else { return }
                    guard send(report, to: device) else { return }
                case .customFrame(let keyColors):
                    guard sendFrame(Frame(keyColors: keyColors, leds: leds), to: device) else { return }
                case .fire, .wheel, .tidal, .wave2:
                    break
                }
            }

            delivered = true
        }
        withDevice(deliver)

        guard delivered else { return false }

        if lighting.isHostRendered {
            let reaction = lighting.activeKeyReaction
            let relay = reaction == nil ? nil : keyPresses
            guard !didShutDown,
                  let effect = Self.renderEffect(for: lighting, seed: Self.clockSeed(),
                                                 geometry: keyReactionGeometry, leds: leds,
                                                 relay: relay),
                  startRenderer(effect: effect, fallback: lighting, relay: relay) else {
                return false
            }
        }

        lastApplied = lighting
        lastError = nil
        return true
    }

    func readBrightness() -> UInt8? {
        haltRenderer(sendingFallback: false)
        var result: UInt8?
        let read: (any LightingHandle) -> Void = { device in
            guard self.send(RazerLighting.getBrightness(), to: device) else { return }
            result = RazerLighting.brightness(fromResponse: self.readResponse(from: device) ?? [])
        }
        withDevice(read)
        return result
    }

    private func withDevice(_ body: (any LightingHandle) -> Void) {
        switch transport.openCommandInterface() {
        case .success(let device):
            lastOpenFailure = nil
            defer { transport.close(device) }
            body(device)
        case .failure(let error):
            lastError = error.message
            guard error.message != lastOpenFailure else { return }
            lastOpenFailure = error.message
            DiagnosticLog.write("підсвітка: USB недоступний (\(error.message))", to: .engine)
        }
    }

    @discardableResult
    private func send(_ report: [UInt8], to handle: any LightingHandle) -> Bool {
        switch transport.send(report, to: handle) {
        case .success:
            return true
        case .failure(let error):
            lastError = error.message
            return false
        }
    }

    private func readResponse(from handle: any LightingHandle) -> [UInt8]? {
        transport.readResponse(from: handle)
    }
}

private struct SimulatedEffect: HostEffect {
    private let effect: Profile.Lighting.Effect
    private let seed: UInt64
    private let leds: [DeviceMap.LED]

    init(effect: Profile.Lighting.Effect, seed: UInt64, leds: [DeviceMap.LED]) {
        self.effect = effect
        self.seed = seed
        self.leds = leds
    }

    mutating func nextFrame(at time: TimeInterval) -> Frame {
        DeviceEffectSimulator.frame(at: time, effect: effect, seed: seed, leds: leds) ?? Frame()
    }

    var isSettled: Bool {
        switch effect {
        case .staticColor, .customFrame:
            return true
        case .off, .breathing, .spectrum, .wave, .reactive, .starlight,
             .fire, .wheel, .tidal, .wave2:
            return false
        }
    }
}

private struct KeyReactionEffect: HostEffect {
    private var base: any HostEffect
    private var ripples: KeyRipples
    private let relay: KeyPressRelay?

    init(base: any HostEffect, settings: KeyReactionSettings, geometry: KeyReactionGeometry,
         seed: UInt64, relay: KeyPressRelay?) {
        self.base = base
        self.ripples = KeyRipples(settings: settings, geometry: geometry, seed: seed)
        self.relay = relay
    }

    mutating func nextFrame(at time: TimeInterval) -> Frame {
        if let relay {
            for keyName in relay.drain() {
                ripples.press(keyName, at: time)
            }
        }
        let frame = base.nextFrame(at: time)
        return ripples.compose(frame, at: time)
    }

    var isSettled: Bool {
        base.isSettled && ripples.isSettled
    }
}
