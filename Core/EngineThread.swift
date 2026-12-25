import Foundation
import CoreFoundation

@globalActor actor EngineActor {
    static let shared = EngineActor()

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        EngineExecutor.shared.asUnownedSerialExecutor()
    }

    nonisolated static var runLoop: CFRunLoop { EngineExecutor.shared.runLoop }
    nonisolated static var isCurrentThread: Bool { Thread.current === EngineExecutor.shared.thread }

    nonisolated static func assumeIsolated<T>(_ body: @EngineActor () throws -> T) rethrows -> T {
        precondition(isCurrentThread, "Потрібен потік движка")
        return try withoutActuallyEscaping(body) { body in
            try autoreleasepool {
                try unsafeBitCast(body, to: (() throws -> T).self)()
            }
        }
    }

    nonisolated static func enqueue(_ body: @escaping @EngineActor @Sendable () -> Void) {
        EngineExecutor.shared.submit { assumeIsolated(body) }
    }

    nonisolated static func performAndWait<T: Sendable>(
        _ body: @EngineActor @Sendable () throws -> T
    ) rethrows -> T {
        if isCurrentThread { return try assumeIsolated(body) }
        return try withoutActuallyEscaping(body) { body in
            let result = EngineThreadResult<T>(operation: body)
            enqueue { result.run() }
            return try result.wait().get()
        }
    }
}

private final class EngineExecutor: SerialExecutor, @unchecked Sendable {
    static let shared = EngineExecutor()
    let thread: Thread
    let runLoop: CFRunLoop
    private let submissionLock = NSLock()

    private init() {
        let startup = EngineThreadResult<CFRunLoop>()
        thread = Thread {
            let loop = CFRunLoopGetCurrent()!
            var context = CFRunLoopSourceContext()
            context.perform = { _ in }
            let source = CFRunLoopSourceCreate(nil, 0, &context)!
            CFRunLoopAddSource(loop, source, .commonModes)
            startup.complete(.success(loop))
            CFRunLoopRun()
        }
        thread.name = "TartarusControl.engine"
        thread.qualityOfService = .userInteractive
        thread.start()
        runLoop = try! startup.wait().get()
    }

    func submit(_ body: @escaping @Sendable () -> Void) {
        submissionLock.lock()
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
            autoreleasepool(invoking: body)
        }
        CFRunLoopWakeUp(runLoop)
        submissionLock.unlock()
    }

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        submit { job.runSynchronously(on: self.asUnownedSerialExecutor()) }
    }

    func checkIsolated() {
        precondition(Thread.current === thread, "Потрібен потік движка")
    }
}

private final class EngineThreadResult<T>: @unchecked Sendable {
    private let condition = NSCondition()
    private var result: Result<T, Error>?
    private var operation: (@EngineActor @Sendable () throws -> T)?

    init(operation: (@EngineActor @Sendable () throws -> T)? = nil) {
        self.operation = operation
    }

    @EngineActor func run() {
        let value = Result {
            defer { operation = nil }
            return try operation!()
        }
        complete(value)
    }

    func complete(_ value: Result<T, Error>) {
        condition.lock()
        result = value
        condition.signal()
        condition.unlock()
    }

    func wait() -> Result<T, Error> {
        condition.lock()
        defer { condition.unlock() }
        while result == nil { condition.wait() }
        return result!
    }
}
