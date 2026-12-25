import Foundation
import IOKit
import IOKit.hid

@EngineActor
final class MouseInterfaceSeizer {
    private(set) var isSeized = false
    private(set) var lastError: String?

    var onButton: (@EngineActor (_ mask: UInt8, _ isDown: Bool) -> Void)?

    var onWheel: (@EngineActor (Int) -> Void)?

    private let vendorID: Int
    private let productID: Int

    private(set) var device: IOHIDDevice?

    private nonisolated let bufferSize = 64
    private nonisolated(unsafe) let buffer: UnsafeMutablePointer<UInt8>

    private var previousButtons: UInt8 = 0

    init(vendorID: Int, productID: Int) {
        self.vendorID = vendorID
        self.productID = productID
        buffer = .allocate(capacity: bufferSize)
        buffer.initialize(repeating: 0, count: bufferSize)
    }

    deinit {
        buffer.deinitialize(count: bufferSize)
        buffer.deallocate()
    }

    func start() {
        guard !isSeized else { return }

        guard let candidate = findMouseInterface() else {
            lastError = String(localized: "The Tartarus mouse interface was not found. The wheel will work as it does from the factory.")
            return
        }

        let result = IOHIDDeviceOpen(candidate, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        guard result == kIOReturnSuccess else {
            let code = String(format: "0x%08X", UInt32(bitPattern: result))
            lastError = result == kIOReturnExclusiveAccess
                ? String(localized: "The mouse interface is already captured by another app (\(code)). Most likely it is SteerMouse.")
                : String(localized: "Could not capture the mouse interface (\(code)).")
            return
        }

        device = candidate
        previousButtons = 0

        registerCallback(on: candidate)
        IOHIDDeviceScheduleWithRunLoop(candidate, EngineActor.runLoop, CFRunLoopMode.commonModes.rawValue)

        isSeized = true
        lastError = nil
    }

    func stop() {
        lastError = nil
        guard let device else { return }
        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(device, EngineActor.runLoop, CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        self.device = nil
        isSeized = false
    }

    private nonisolated func registerCallback(on device: IOHIDDevice) {
        IOHIDDeviceRegisterInputReportCallback(
            device, buffer, bufferSize,
            { context, _, _, _, _, report, length in
                guard let context else { return }
                let seizer = Unmanaged<MouseInterfaceSeizer>.fromOpaque(context).takeUnretainedValue()
                guard length >= 4 else { return }
                let buttons = report[0]
                let wheel = Int8(bitPattern: report[3])
                EngineActor.assumeIsolated { seizer.handle(buttons: buttons, wheel: wheel) }
            },
            Unmanaged.passUnretained(self).toOpaque()
        )
    }

    private func handle(buttons: UInt8, wheel: Int8) {
        if wheel != 0 {
            onWheel?(wheel > 0 ? 1 : -1)
        }

        let pressed = MouseButtonMask.pressed(previous: previousButtons, current: buttons)
        let released = MouseButtonMask.released(previous: previousButtons, current: buttons)
        previousButtons = buttons
        if pressed != 0 {
            onButton?(pressed, true)
        }
        if released != 0 {
            onButton?(released, false)
        }
    }

    private func findMouseInterface() -> IOHIDDevice? {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let criteria: [String: Any] = [
            kIOHIDVendorIDKey as String: vendorID,
            kIOHIDProductIDKey as String: productID,
        ]
        IOHIDManagerSetDeviceMatching(manager, criteria as CFDictionary)

        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return nil }

        return devices.first { device in
            let page = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? 0
            let usage = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? Int ?? 0
            return page == 0x01 && usage == 0x02
        }
    }
}
