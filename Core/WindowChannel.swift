import Foundation

enum WindowDisconnectReason: Equatable, Sendable {
    case eof
    case socketError(Int32)
    case badFrame
    case frameTooLarge
    case outboxOverflow
    case protocolMismatch
    case requestTimeout
    case closed
}

enum WindowChannelSlot: Sendable {
    case snapshot
    case frame
}

enum WindowChannelSyncRead: Sendable {
    case data([Data])
    case timeout
    case disconnected(WindowDisconnectReason)
}

struct WindowFrameParser: Sendable {
    let frameLimit: Int
    private var buffer = Data()

    init(frameLimit: Int) {
        self.frameLimit = frameLimit
    }

    var bufferedByteCount: Int { buffer.count }

    mutating func append(_ data: Data) throws -> [Data] {
        buffer.append(data)
        var frames: [Data] = []
        while buffer.count >= 4 {
            let header = [UInt8](buffer.prefix(4))
            let length = (UInt32(header[0]) << 24)
                | (UInt32(header[1]) << 16)
                | (UInt32(header[2]) << 8)
                | UInt32(header[3])
            if Int(length) > frameLimit {
                throw WindowFrameError.tooLarge
            }
            let total = 4 + Int(length)
            guard buffer.count >= total else { break }
            frames.append(Data(buffer.dropFirst(4).prefix(Int(length))))
            buffer = Data(buffer.dropFirst(total))
        }
        return frames
    }
}

enum WindowFrameError: Error {
    case tooLarge

    var reason: WindowDisconnectReason {
        switch self {
        case .tooLarge: return .frameTooLarge
        }
    }
}

nonisolated func windowHopToMain(_ body: @escaping @MainActor @Sendable () -> Void) {
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            body()
        }
    }
}

nonisolated func windowPerformOnMainRunLoop(
    _ body: @escaping @MainActor @Sendable () -> Void
) {
    let runLoop = CFRunLoopGetMain()
    CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
        MainActor.assumeIsolated { body() }
    }
    CFRunLoopWakeUp(runLoop)
}

nonisolated func makeWindowValueHop<Value: Sendable>(
    _ body: @escaping @MainActor @Sendable (Value) -> Void
) -> @Sendable (Value) -> Void {
    { value in
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                body(value)
            }
        }
    }
}

nonisolated func windowScheduleOnMain(
    after delay: TimeInterval,
    _ body: @escaping @MainActor @Sendable () -> Void
) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        MainActor.assumeIsolated {
            body()
        }
    }
}

final class WindowChannelWire<Incoming: Decodable & Sendable>: @unchecked Sendable {
    private let fd: Int32
    private let queue: DispatchQueue
    private let readSource: DispatchSourceRead
    private let writeSource: DispatchSourceWrite
    private let onMessage: @Sendable (Incoming) -> Void
    private let onDisconnect: @Sendable (WindowDisconnectReason) -> Void
    private let decoder = JSONDecoder()

    private var parser: WindowFrameParser
    private let frameLimit: Int
    private let outboxLimit: Int

    private var outbox = Data()
    private var outboxOffset = 0

    private var snapshotSlot: Data?
    private var frameSlot: Data?

    private var closed = false
    private var started = false
    private var readingPaused = false
    private var writeActive = false
    private var writeClosed = false

    init(
        fd: Int32,
        frameLimit: Int,
        outboxLimit: Int,
        onMessage: @escaping @Sendable (Incoming) -> Void,
        onDisconnect: @escaping @Sendable (WindowDisconnectReason) -> Void
    ) {
        self.fd = fd
        self.frameLimit = frameLimit
        self.outboxLimit = outboxLimit
        self.parser = WindowFrameParser(frameLimit: frameLimit)
        self.onMessage = onMessage
        self.onDisconnect = onDisconnect
        self.queue = DispatchQueue(label: "photo.redkov.TartarusControl.window-channel")
        self.readSource = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        self.writeSource = DispatchSource.makeWriteSource(fileDescriptor: fd, queue: queue)

        readSource.setEventHandler { [weak self] in self?.drain() }
        writeSource.setEventHandler { [weak self] in self?.flush() }

        var one: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one,
                       socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.closed, !self.started else { return }
            self.started = true
            self.readSource.resume()
        }
    }

    func close(reason: WindowDisconnectReason) {
        queue.async { [weak self] in
            guard let self else { return }
            self.finish(reason)
        }
    }

    func stop() {
        queue.sync {
            self.finish(nil)
        }
    }

    func enqueue(_ data: Data, slot: WindowChannelSlot?) {
        queue.async { [weak self] in
            guard let self, !self.closed, !self.writeClosed else { return }
            if let slot {
                switch slot {
                case .snapshot: self.snapshotSlot = data
                case .frame: self.frameSlot = data
                }
                self.activateWrite()
                return
            }
            guard self.outbox.count - self.outboxOffset + data.count <= self.outboxLimit else {
                self.finish(.outboxOverflow)
                return
            }
            self.outbox.append(data)
            self.activateWrite()
        }
    }

    private func activateWrite() {
        guard !closed, !writeActive else { return }
        writeActive = true
        writeSource.resume()
    }

    private func flush() {
        guard !closed else { return }
        takeSlotsIfIdle()
        while outboxOffset < outbox.count {
            let remaining = outbox.count - outboxOffset
            let written = outbox.withUnsafeBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return write(fd, base.advanced(by: outboxOffset), remaining)
            }
            if written > 0 {
                outboxOffset += written
            } else if written < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) {
                return
            } else if written < 0 && errno == EINTR {
                continue
            } else if written < 0 && (errno == EPIPE || errno == ENOTCONN) {
                stopWriting()
                return
            } else {
                finish(.socketError(written < 0 ? errno : EPIPE))
                return
            }
        }
        takeSlotsIfIdle()
        if outboxOffset >= outbox.count {
            outbox = Data()
            outboxOffset = 0
            if writeActive {
                writeActive = false
                writeSource.suspend()
            }
        }
    }

    private func stopWriting() {
        writeClosed = true
        outbox = Data()
        outboxOffset = 0
        snapshotSlot = nil
        frameSlot = nil
        if writeActive {
            writeActive = false
            writeSource.suspend()
        }
    }

    private func takeSlotsIfIdle() {
        guard outboxOffset >= outbox.count else { return }
        outbox = Data()
        outboxOffset = 0
        if let snapshot = snapshotSlot {
            snapshotSlot = nil
            outbox.append(snapshot)
        }
        if let frame = frameSlot {
            frameSlot = nil
            outbox.append(frame)
        }
    }

    private func drain() {
        guard !closed, started, !readingPaused else { return }
        var chunk = [UInt8](repeating: 0, count: Timings.windowReadChunk)
        while !closed {
            let count = chunk.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return read(fd, base, raw.count)
            }
            if count > 0 {
                do {
                    for payload in try parser.append(Data(chunk[0..<count])) {
                        deliver(payload)
                    }
                } catch let error as WindowFrameError {
                    finish(error.reason)
                    return
                } catch {
                    finish(.badFrame)
                    return
                }
            } else if count == 0 {
                finish(.eof)
                return
            } else if errno == EAGAIN || errno == EWOULDBLOCK {
                return
            } else if errno == EINTR {
                continue
            } else {
                finish(.socketError(errno))
                return
            }
        }
    }

    private func deliver(_ payload: Data) {
        do {
            let message = try decoder.decode(Incoming.self, from: payload)
            onMessage(message)
        } catch {
            finish(.badFrame)
        }
    }

    func beginSynchronousRead() -> WindowFrameParser {
        queue.sync {
            readingPaused = true
            let partial = parser
            parser = WindowFrameParser(frameLimit: frameLimit)
            return partial
        }
    }

    func finishSynchronousRead(parser: WindowFrameParser,
                               disconnect reason: WindowDisconnectReason?) {
        queue.async { [weak self] in
            guard let self else { return }
            if let reason {
                self.finish(reason)
            } else {
                self.parser = parser
                self.readingPaused = false
            }
        }
    }

    func flushSynchronously(limit: TimeInterval) -> Bool {
        queue.sync {
            guard !closed, !writeClosed else { return false }
            let deadline = ProcessInfo.processInfo.systemUptime + max(0, limit)

            while true {
                takeSlotsIfIdle()
                while outboxOffset < outbox.count {
                    let remaining = outbox.count - outboxOffset
                    let written = outbox.withUnsafeBytes { raw -> Int in
                        guard let base = raw.baseAddress else { return -1 }
                        return write(fd, base.advanced(by: outboxOffset), remaining)
                    }
                    if written > 0 {
                        outboxOffset += written
                        continue
                    }
                    if written < 0 && errno == EINTR { continue }
                    if written < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) {
                        let left = deadline - ProcessInfo.processInfo.systemUptime
                        guard left > 0 else { return false }
                        var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                        let polled = poll(&descriptor, 1, Int32(left * 1000))
                        if polled < 0 && errno == EINTR { continue }
                        guard polled > 0 else { return false }
                        continue
                    }
                    finish(.socketError(written < 0 ? errno : EPIPE))
                    return false
                }
                outbox = Data()
                outboxOffset = 0
                if snapshotSlot == nil && frameSlot == nil { return true }
            }
        }
    }

    private func finish(_ reason: WindowDisconnectReason?) {
        guard !closed else { return }
        closed = true
        if !started {
            started = true
            readSource.resume()
        }
        readSource.cancel()
        if !writeActive {
            writeActive = true
            writeSource.resume()
        }
        writeSource.cancel()
        Darwin.close(fd)
        if let reason {
            onDisconnect(reason)
        }
    }
}

@MainActor
final class WindowChannel<Incoming: Decodable & Sendable,
                          Outgoing: Encodable & Sendable> {
    private let fd: Int32
    private let frameLimit: Int
    private let encoder = JSONEncoder()

    private nonisolated(unsafe) var wire: WindowChannelWire<Incoming>?

    private var didDisconnect = false

    var onMessage: ((Incoming) -> Void)?
    var onDisconnect: ((WindowDisconnectReason) -> Void)?

    var isOpen: Bool { !didDisconnect }

    init(fd: Int32,
         frameLimit: Int = Timings.windowFrameLimit,
         outboxLimit: Int = Timings.windowOutboxLimit) {
        self.fd = fd
        self.frameLimit = frameLimit
        self.wire = nil

        let onMessage = makeWindowValueHop { [weak self] (message: Incoming) in
            self?.deliver(message)
        }
        let onDisconnect = makeWindowValueHop { [weak self] (reason: WindowDisconnectReason) in
            self?.finish(reason)
        }
        wire = WindowChannelWire(fd: fd,
                                 frameLimit: frameLimit,
                                 outboxLimit: outboxLimit,
                                 onMessage: onMessage,
                                 onDisconnect: onDisconnect)
    }

    deinit {
        wire?.stop()
    }

    func start() {
        wire?.start()
    }

    func send(_ message: Outgoing) {
        guard isOpen, let frame = encode(message) else { return }
        wire?.enqueue(frame, slot: nil)
    }

    func send(_ message: Outgoing, slot: WindowChannelSlot) {
        guard isOpen, let frame = encode(message) else { return }
        wire?.enqueue(frame, slot: slot)
    }

    func send(_ messages: [Outgoing]) {
        guard isOpen, !messages.isEmpty else { return }
        var frame = Data()
        for message in messages {
            guard let encoded = encode(message) else { return }
            frame.append(encoded)
        }
        wire?.enqueue(frame, slot: nil)
    }

    func close() {
        close(reason: .closed)
    }

    func close(reason: WindowDisconnectReason) {
        guard !didDisconnect else { return }
        wire?.close(reason: reason)
        finish(reason)
    }

    func beginSynchronousRead() -> WindowFrameParser {
        wire?.beginSynchronousRead() ?? WindowFrameParser(frameLimit: frameLimit)
    }

    func finishSynchronousRead(parser: WindowFrameParser,
                               disconnect reason: WindowDisconnectReason? = nil) {
        wire?.finishSynchronousRead(parser: parser, disconnect: reason)
        if let reason { finish(reason) }
    }

    func flushSynchronously(limit: TimeInterval) -> Bool {
        guard isOpen, let wire else { return false }
        return wire.flushSynchronously(limit: limit)
    }

    func readSynchronously(parser: inout WindowFrameParser,
                           timeout: TimeInterval) -> WindowChannelSyncRead {
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let milliseconds = Int32(max(0, timeout) * 1000)
        let polled = poll(&descriptor, 1, milliseconds)
        if polled == 0 { return .timeout }
        if polled < 0 {
            if errno == EINTR { return .data([]) }
            return .disconnected(.socketError(errno))
        }

        var frames: [Data] = []
        var chunk = [UInt8](repeating: 0, count: Timings.windowReadChunk)
        while true {
            let count = chunk.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return read(fd, base, raw.count)
            }
            if count > 0 {
                do {
                    frames += try parser.append(Data(chunk[0..<count]))
                } catch let error as WindowFrameError {
                    return .disconnected(error.reason)
                } catch {
                    return .disconnected(.badFrame)
                }
            } else if count == 0 {
                return .disconnected(.eof)
            } else if errno == EAGAIN || errno == EWOULDBLOCK {
                return .data(frames)
            } else if errno == EINTR {
                continue
            } else {
                return .disconnected(.socketError(errno))
            }
        }
    }

    private func encode(_ message: Outgoing) -> Data? {
        guard let payload = try? encoder.encode(message) else { return nil }
        guard payload.count <= frameLimit else {
            close(reason: .frameTooLarge)
            return nil
        }
        var frame = Data(capacity: payload.count + 4)
        withUnsafeBytes(of: UInt32(payload.count).bigEndian) { frame.append(contentsOf: $0) }
        frame.append(payload)
        return frame
    }

    private func deliver(_ message: Incoming) {
        guard !didDisconnect else { return }
        onMessage?(message)
    }

    private func finish(_ reason: WindowDisconnectReason) {
        guard !didDisconnect else { return }
        didDisconnect = true
        onDisconnect?(reason)
    }
}
