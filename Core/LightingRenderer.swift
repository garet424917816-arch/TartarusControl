import Foundation

protocol FrameSink: Sendable {
    @discardableResult
    func deliver(_ frame: Frame) -> Bool
}

final class LightingRenderer: @unchecked Sendable {
    private let interval: TimeInterval

    private let lightingQueue = DispatchQueue(
        label: "photo.redkov.TartarusControl.lighting",
        qos: .utility
    )

    private var timer: DispatchSourceTimer?
    private var effect: (any HostEffect)?
    private var sink: (any FrameSink)?
    private var lastFrame: Frame?

    private var onFrame: (@Sendable (Frame) -> Void)?
    private var startTime: DispatchTime?

    private var relay: KeyPressRelay?

    private var sleeping = false

    private var generation: UInt64 = 0

    init(interval: TimeInterval = Timings.lightingFrameInterval) {
        self.interval = interval
    }

    func start(effect: any HostEffect, sink: any FrameSink,
               onFrame: (@Sendable (Frame) -> Void)? = nil,
               relay: KeyPressRelay? = nil) {
        dispatchPrecondition(condition: .notOnQueue(lightingQueue))
        lightingQueue.sync {
            stopOnQueue()

            self.effect = effect
            self.sink = sink
            self.onFrame = onFrame
            self.startTime = DispatchTime.now()
            self.lastFrame = nil

            let timer = makeTimerSource()
            timer.resume()
            self.timer = timer
            if let relay {
                self.relay = relay
                let token = generation
                attachRelay(relay, generation: token)
            }
        }
    }

    @discardableResult
    func stop() -> Frame? {
        dispatchPrecondition(condition: .notOnQueue(lightingQueue))
        return lightingQueue.sync {
            let last = lastFrame
            stopOnQueue()
            return last
        }
    }

    var isRunning: Bool {
        dispatchPrecondition(condition: .notOnQueue(lightingQueue))
        return lightingQueue.sync { timer != nil }
    }

    private func stopOnQueue() {
        generation &+= 1
        relay?.detach()
        relay = nil
        sleeping = false
        timer?.cancel()
        timer = nil
        effect = nil
        sink = nil
        onFrame = nil
        lastFrame = nil
        startTime = nil
    }

    private nonisolated func attachRelay(_ relay: KeyPressRelay, generation token: UInt64) {
        let queue = lightingQueue
        relay.attach { [weak self] in
            queue.async { [weak self] in
                self?.wakeOnQueue(generation: token)
            }
        }
    }

    private func wakeOnQueue(generation token: UInt64) {
        guard token == generation, timer != nil, effect != nil, sleeping else { return }
        sleeping = false
        timer?.schedule(deadline: .now(), repeating: interval)
    }

    private nonisolated func makeTimerSource() -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: lightingQueue)
        let interval = self.interval
        timer.schedule(deadline: .now(), repeating: interval)
        timer.setEventHandler { [self] in
            handleTimerTick()
        }
        return timer
    }

    private func handleTimerTick() {
        guard timer != nil, var currentEffect = effect, let currentSink = sink,
              let currentStart = startTime else { return }

        let seconds = Double(DispatchTime.now().uptimeNanoseconds
                             - currentStart.uptimeNanoseconds) / 1_000_000_000
        let frame = currentEffect.nextFrame(at: seconds)
        effect = currentEffect
        guard currentSink.deliver(frame) else { return }
        lastFrame = frame
        onFrame?(frame)

        if currentEffect.isSettled, relay?.markAsleepIfIdle() ?? true {
            sleeping = true
            timer?.schedule(deadline: .distantFuture, repeating: .never)
        }
    }
}
