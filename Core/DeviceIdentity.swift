import CoreGraphics
import Foundation
import IOKit
import IOKit.hid

@EngineActor
final class DeviceIdentity {
    private typealias CopyIOHIDEventFn = @convention(c) (CGEvent) -> Unmanaged<AnyObject>?
    private typealias GetSenderIDFn = @convention(c) (AnyObject) -> UInt64

    typealias OwnerResolver = (UInt64) -> Bool

    private let copyIOHIDEvent: CopyIOHIDEventFn?
    private let getSenderID: GetSenderIDFn?

    private let resolver: OwnerResolver

    private var cache: [UInt64: Bool] = [:]

    private var pending: Set<UInt64> = []

    private nonisolated(unsafe) var notificationPort: IONotificationPortRef?
    private nonisolated(unsafe) var firstMatchIterator: io_iterator_t = 0

    enum SetupError: LocalizedError {
        case symbolsMissing

        var errorDescription: String? {
            String(localized: "This macOS version has no CGEventCopyIOHIDEvent or IOHIDEventGetSenderID. Recognizing the device at the event level is not possible.")
        }
    }

    init(vendorID: Int, productID: Int) throws {
        guard let cgHandle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let ioKitHandle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let copySymbol = dlsym(cgHandle, "CGEventCopyIOHIDEvent"),
              let senderSymbol = dlsym(ioKitHandle, "IOHIDEventGetSenderID") else {
            throw SetupError.symbolsMissing
        }

        self.copyIOHIDEvent = unsafeBitCast(copySymbol, to: CopyIOHIDEventFn.self)
        self.getSenderID = unsafeBitCast(senderSymbol, to: GetSenderIDFn.self)
        self.resolver = Self.registryResolver(vendorID: vendorID, productID: productID)
    }

    init(resolver: @escaping OwnerResolver) {
        self.copyIOHIDEvent = nil
        self.getSenderID = nil
        self.resolver = resolver
    }

    deinit {
        if firstMatchIterator != 0 { IOObjectRelease(firstMatchIterator) }
        if let notificationPort { IONotificationPortDestroy(notificationPort) }
    }

    func invalidate() {
        cache.removeAll(keepingCapacity: true)
        pending.removeAll(keepingCapacity: true)
    }

    func warm(senderIDs: [UInt64]) {
        for senderID in senderIDs where senderID != 0 {
            guard cache[senderID] == nil else { continue }
            cache[senderID] = resolver(senderID)
        }
    }

    func warmCache() {
        let matching = IOServiceMatching("IOHIDInterface")
        var interfaces: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &interfaces) == KERN_SUCCESS else {
            return
        }
        defer { IOObjectRelease(interfaces) }

        var senderIDs: [UInt64] = []
        while case let interface = IOIteratorNext(interfaces), interface != 0 {
            defer { IOObjectRelease(interface) }

            var children: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(interface, kIOServicePlane, &children) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(children) }

            while case let child = IOIteratorNext(children), child != 0 {
                var entryID: UInt64 = 0
                if IORegistryEntryGetRegistryEntryID(child, &entryID) == KERN_SUCCESS, entryID != 0 {
                    senderIDs.append(entryID)
                }
                IOObjectRelease(child)
            }
        }
        warm(senderIDs: senderIDs)
    }

    @discardableResult
    func startSourceWatching() -> String? {
        guard notificationPort == nil else { return nil }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            return String(localized: "could not create the notification port for new HID event sources")
        }
        notificationPort = port
        CFRunLoopAddSource(EngineActor.runLoop,
                           IONotificationPortGetRunLoopSource(port).takeUnretainedValue(),
                           .commonModes)

        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback = Self.sourceCallback()
        let result = IOServiceAddMatchingNotification(
            port, kIOFirstMatchNotification, IOServiceMatching("IOHIDEventService"),
            callback, context, &firstMatchIterator)
        guard result == KERN_SUCCESS else {
            let code = String(format: "0x%08X", UInt32(bitPattern: result))
            stopSourceWatching()
            return String(localized: "could not subscribe to HID event source arrivals: \(code)")
        }
        absorbPublishedEventServices(firstMatchIterator)
        return nil
    }

    func stopSourceWatching() {
        if firstMatchIterator != 0 {
            IOObjectRelease(firstMatchIterator)
            firstMatchIterator = 0
        }
        if let notificationPort {
            IONotificationPortDestroy(notificationPort)
            self.notificationPort = nil
        }
    }

    func eventServicePublished(registryID: UInt64) {
        warm(senderIDs: [registryID])
    }

    private func absorbPublishedEventServices(_ iterator: io_iterator_t) {
        var senderIDs: [UInt64] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            var entryID: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(service, &entryID) == KERN_SUCCESS, entryID != 0 {
                senderIDs.append(entryID)
            }
            IOObjectRelease(service)
        }
        warm(senderIDs: senderIDs)
    }

    func isFromDevice(_ event: CGEvent) -> Bool {
        guard let copyIOHIDEvent, let getSenderID else { return false }
        guard let hidEvent = copyIOHIDEvent(event) else {
            return false
        }
        let sender = getSenderID(hidEvent.takeRetainedValue())
        guard sender != 0 else { return false }
        return isFromDevice(senderID: sender)
    }

    func isFromDevice(senderID: UInt64) -> Bool {
        guard senderID != 0 else { return false }
        if let cached = cache[senderID] { return cached }
        scheduleResolution(for: senderID)
        return false
    }

    private func scheduleResolution(for senderID: UInt64) {
        guard pending.insert(senderID).inserted else { return }
        EngineActor.enqueue { [weak self] in
            guard let self else { return }
            self.pending.remove(senderID)
            self.cache[senderID] = self.resolver(senderID)
        }
    }

    private nonisolated static func sourceCallback() -> IOServiceMatchingCallback {
        { context, iterator in
            guard let context else { return }
            let identity = Unmanaged<DeviceIdentity>.fromOpaque(context).takeUnretainedValue()
            EngineActor.assumeIsolated { identity.absorbPublishedEventServices(iterator) }
        }
    }

    private static func registryResolver(vendorID: Int, productID: Int) -> OwnerResolver {
        { senderID in
            resolveOwner(of: senderID, vendorID: vendorID, productID: productID)
        }
    }

    private static func resolveOwner(of senderID: UInt64, vendorID: Int, productID: Int) -> Bool {
        guard let matching = IORegistryEntryIDMatching(senderID) else { return false }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }

        var current = service
        IOObjectRetain(current)
        defer { IOObjectRelease(current) }

        for _ in 0..<6 {
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS else {
                return false
            }
            IOObjectRelease(current)
            current = parent

            let vendor = IORegistryEntryCreateCFProperty(current, "idVendor" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int
            let product = IORegistryEntryCreateCFProperty(current, "idProduct" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int

            if let vendor, let product {
                return vendor == vendorID && product == productID
            }
        }
        return false
    }
}
