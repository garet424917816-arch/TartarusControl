import Foundation
import IOKit
import IOKit.hid

@MainActor
final class DeviceWatcher: ObservableObject {
    @Published private(set) var isPresent = false

    @Published private(set) var startFailed = false

    @Published private(set) var interfaceCount = 0

    var onChange: ((Bool) -> Void)?

    private let vendorID: Int
    private let productID: Int

    private let journal: DiagnosticLog.Journal?

    private nonisolated(unsafe) var port: IONotificationPortRef?
    private nonisolated(unsafe) var matchedIterator: io_iterator_t = 0
    private nonisolated(unsafe) var terminatedIterator: io_iterator_t = 0
    private var pendingRefresh: DispatchWorkItem?
    private var didInitialScan = false

    private var sawTermination = false

    init(vendorID: Int, productID: Int, journal: DiagnosticLog.Journal? = .engine) {
        self.vendorID = vendorID
        self.productID = productID
        self.journal = journal
    }

    deinit {
        if matchedIterator != 0 { IOObjectRelease(matchedIterator) }
        if terminatedIterator != 0 { IOObjectRelease(terminatedIterator) }
        if let port { IONotificationPortDestroy(port) }
    }

    func start() {
        guard port == nil else { return }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            log("не вдалося створити порт нотифікацій IOKit")
            if !startFailed { startFailed = true }
            return
        }
        self.port = port

        CFRunLoopAddSource(CFRunLoopGetMain(),
                           IONotificationPortGetRunLoopSource(port).takeUnretainedValue(),
                           .commonModes)

        let context = Unmanaged.passUnretained(self).toOpaque()

        let callback: IOServiceMatchingCallback = { context, iterator in
            drain(iterator)
            guard let context else { return }
            let watcher = Unmanaged<DeviceWatcher>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                watcher.scheduleRefresh(afterTermination: iterator == watcher.terminatedIterator)
            }
        }

        let matchedResult = IOServiceAddMatchingNotification(
            port, kIOMatchedNotification, matchingDictionary(),
            callback, context, &matchedIterator)
        let terminatedResult = IOServiceAddMatchingNotification(
            port, kIOTerminatedNotification, matchingDictionary(),
            callback, context, &terminatedIterator)

        var failed = false
        if matchedResult != KERN_SUCCESS {
            failed = true
            discardRegistration(matchedResult, iterator: &matchedIterator, what: "появу")
        }
        if terminatedResult != KERN_SUCCESS {
            failed = true
            discardRegistration(terminatedResult, iterator: &terminatedIterator, what: "зникнення")
        }
        if startFailed != failed { startFailed = failed }

        if matchedResult == KERN_SUCCESS { drain(matchedIterator) }
        if terminatedResult == KERN_SUCCESS { drain(terminatedIterator) }
        refresh()
    }

    private func discardRegistration(_ result: kern_return_t, iterator: inout io_iterator_t, what: String) {
        let code = String(format: "0x%08X", UInt32(bitPattern: result))
        log("не вдалося підписатися на \(what) пристрою: \(code)")
        if iterator != 0 {
            IOObjectRelease(iterator)
            iterator = 0
        }
    }

    func stop() {
        pendingRefresh?.cancel()
        pendingRefresh = nil
        if startFailed { startFailed = false }
        if matchedIterator != 0 {
            IOObjectRelease(matchedIterator)
            matchedIterator = 0
        }
        if terminatedIterator != 0 {
            IOObjectRelease(terminatedIterator)
            terminatedIterator = 0
        }
        if let port {
            IONotificationPortDestroy(port)
            self.port = nil
        }
    }

    private func scheduleRefresh(afterTermination: Bool) {
        if afterTermination { sawTermination = true }
        pendingRefresh?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.refresh() }
        pendingRefresh = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Timings.deviceSettleDelay, execute: item)
    }

    private func refresh() {
        let count = currentInterfaceCount()
        let present = count > 0
        let wasGone = sawTermination
        sawTermination = false

        interfaceCount = count

        guard didInitialScan else {
            didInitialScan = true
            isPresent = present
            log(present ? "стартовий стан: підключено, інтерфейсів \(count)"
                        : "стартовий стан: пристрою не видно")
            return
        }

        if present == isPresent {
            guard present, wasGone else { return }
            log("пристрій перепідключено в межах склейки, інтерфейсів \(count)")
            onChange?(true)
            return
        }
        isPresent = present
        log(present ? "пристрій підключено, інтерфейсів \(count)" : "пристрій зник")
        onChange?(present)
    }

    private func currentInterfaceCount() -> Int {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           matchingDictionary(),
                                           &iterator) == KERN_SUCCESS else { return 0 }
        defer { IOObjectRelease(iterator) }

        var count = 0
        while case let service = IOIteratorNext(iterator), service != 0 {
            IOObjectRelease(service)
            count += 1
        }
        return count
    }

    private func matchingDictionary() -> CFDictionary {
        let matching = IOServiceMatching(kIOHIDDeviceKey) as NSMutableDictionary
        matching[kIOHIDVendorIDKey] = vendorID
        matching[kIOHIDProductIDKey] = productID
        return matching as CFDictionary
    }

    private func log(_ message: String) {
        guard let journal else { return }
        DiagnosticLog.write(message, to: journal)
    }
}

private func drain(_ iterator: io_iterator_t) {
    while case let service = IOIteratorNext(iterator), service != 0 {
        IOObjectRelease(service)
    }
}
