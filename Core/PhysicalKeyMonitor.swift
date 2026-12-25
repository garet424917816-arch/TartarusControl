import CoreGraphics
import Foundation
import IOKit
import IOKit.hid

@EngineActor
final class PhysicalKeyMonitor {
    struct Verdict {
        let isHeld: Bool
        let reason: String
    }

    private let vendorID: Int
    private let productID: Int

    private nonisolated(unsafe) var manager: IOHIDManager?
    private var isOpen = false

    private(set) var openFailed = false

    private var state = PhysicalKeyState()

    private var lastStateLossLogAt: TimeInterval?

    private var elementsByDevice: [IOHIDDevice: [CGKeyCode: [CachedElement]]] = [:]

    private struct CachedElement {
        let element: IOHIDElement
        let emptyValue: IOHIDValue
    }

    private static let getValueWithoutUpdate: UInt32 = 0x0004_0000

    init(vendorID: Int, productID: Int) {
        self.vendorID = vendorID
        self.productID = productID
    }

    deinit {
        assert(manager == nil,
               "PhysicalKeyMonitor звільнено із зареєстрованими колбеками IOKit: власник забув stop()")
    }

    func start() {
        guard manager == nil else { return }
        reset(reason: "старт монітора")
        openFailed = false
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: vendorID,
            kIOHIDProductIDKey: productID,
            kIOHIDPrimaryUsagePageKey: 0x01,
            kIOHIDPrimaryUsageKey: 0x06,
        ] as CFDictionary)
        self.manager = manager
        registerCallbacks(on: manager)
        IOHIDManagerScheduleWithRunLoop(manager, EngineActor.runLoop, CFRunLoopMode.commonModes.rawValue)

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else {
            let code = String(format: "0x%08X", UInt32(bitPattern: result))
            DiagnosticLog.write("HID-монітор фізичних клавіш: помилка відкриття \(code)", to: .engine)
            stop()
            openFailed = true
            return
        }
        isOpen = true
        let count = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>)?.count ?? 0
        DiagnosticLog.write("HID-монітор фізичних клавіш відкрито: інтерфейсів \(count)", to: .engine)
    }

    func stop() {
        isOpen = false
        if let manager {
            IOHIDManagerRegisterInputValueCallback(manager, nil, nil)
            IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
            IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(manager, EngineActor.runLoop, CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            self.manager = nil
        }
        elementsByDevice.removeAll()
        reset(reason: "зупинка монітора")
    }

    func reset(reason: String) {
        let cleared = state.heldUsages
        state.reset()
        logStateLoss(reason: reason, cleared: cleared)
    }

    func isHeld(_ keyCode: CGKeyCode) -> Bool {
        guard isOpen, state.isHeld(keyCode) else { return false }
        return isHeldInKernel(keyCode)
    }

    func check(_ keyCode: CGKeyCode) -> Verdict {
        guard isOpen else {
            return Verdict(isHeld: false,
                           reason: "монітор закритий (не відкрився або зупинений)")
        }
        let callbackHeld = state.isHeld(keyCode)
        var kernelHeld = false
        var readError: String?
        var devicesWithCode = 0
        var elementsWithCode = 0
        for (device, elementsByKeyCode) in elementsByDevice {
            let cached = elementsByKeyCode[keyCode] ?? []
            if !cached.isEmpty { devicesWithCode += 1 }
            for element in cached {
                elementsWithCode += 1
                var value = Unmanaged.passUnretained(element.emptyValue)
                let result = IOHIDDeviceGetValueWithOptions(
                    device, element.element, &value, Self.getValueWithoutUpdate
                )
                if result != kIOReturnSuccess {
                    if readError == nil {
                        readError = String(format: "0x%08X", UInt32(bitPattern: result))
                    }
                    continue
                }
                if IOHIDValueGetIntegerValue(value.takeUnretainedValue()) != 0 {
                    kernelHeld = true
                }
            }
        }
        if callbackHeld, readError == nil, kernelHeld {
            return Verdict(isHeld: true, reason: "")
        }

        let kernel: String
        if let readError {
            kernel = "помилка читання \(readError)"
                + " (пристроїв з кодом: \(devicesWithCode), елементів: \(elementsWithCode))"
        } else if elementsWithCode == 0 {
            kernel = "немає кешованих елементів з кодом"
                + " (пристроїв у кеші: \(elementsByDevice.count))"
        } else {
            kernel = kernelHeld
                ? "утримується"
                : "відпущено (пристроїв з кодом: \(devicesWithCode), елементів: \(elementsWithCode))"
        }
        let callback = callbackHeld
            ? "колбек-стан: утримується"
            : "колбек-стан: код \(keyCode) не утримується"
              + " (зараз у стані: \(Self.describeUsages(state.heldUsages)))"
        return Verdict(isHeld: false, reason: "\(callback); ядро: \(kernel)")
    }

    func isHeldInKernel(_ keyCode: CGKeyCode) -> Bool {
        guard isOpen else { return false }
        var kernelHeld = false
        for (device, elementsByKeyCode) in elementsByDevice {
            for cached in elementsByKeyCode[keyCode] ?? [] {
                var value = Unmanaged.passUnretained(cached.emptyValue)
                let result = IOHIDDeviceGetValueWithOptions(
                    device, cached.element, &value, Self.getValueWithoutUpdate
                )
                guard result == kIOReturnSuccess else { return false }
                if IOHIDValueGetIntegerValue(value.takeUnretainedValue()) != 0 {
                    kernelHeld = true
                }
            }
        }
        return kernelHeld
    }

    private nonisolated func registerCallbacks(on manager: IOHIDManager) {
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, _, value in
            guard let context else { return }
            let monitor = Unmanaged<PhysicalKeyMonitor>.fromOpaque(context).takeUnretainedValue()
            guard result == kIOReturnSuccess else {
                let code = String(format: "0x%08X", UInt32(bitPattern: result))
                EngineActor.assumeIsolated {
                    monitor.reset(reason: "колбек значень HID віддав помилку \(code)")
                }
                return
            }
            let element = IOHIDValueGetElement(value)
            guard IOHIDElementGetUsagePage(element) == 0x07 else { return }
            let usage = IOHIDElementGetUsage(element)
            let pressed = IOHIDValueGetIntegerValue(value) != 0
            EngineActor.assumeIsolated {
                monitor.apply(usage: usage, pressed: pressed)
            }
        }, context)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, result, _, device in
            guard let context else { return }
            let monitor = Unmanaged<PhysicalKeyMonitor>.fromOpaque(context).takeUnretainedValue()
            let deviceAddress = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
            EngineActor.assumeIsolated {
                let device = Unmanaged<IOHIDDevice>.fromOpaque(
                    UnsafeRawPointer(bitPattern: deviceAddress)!
                ).takeUnretainedValue()
                guard result == kIOReturnSuccess else {
                    let code = String(format: "0x%08X", UInt32(bitPattern: result))
                    monitor.remove(device: device,
                                   reason: "matching-колбек віддав помилку \(code)")
                    return
                }
                monitor.cacheElements(for: device)
            }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context else { return }
            let monitor = Unmanaged<PhysicalKeyMonitor>.fromOpaque(context).takeUnretainedValue()
            let deviceAddress = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
            EngineActor.assumeIsolated {
                let device = Unmanaged<IOHIDDevice>.fromOpaque(
                    UnsafeRawPointer(bitPattern: deviceAddress)!
                ).takeUnretainedValue()
                monitor.remove(device: device, reason: "removal-колбек: інтерфейс зник")
            }
        }, context)
    }

    private func cacheElements(for device: IOHIDDevice) {
        guard manager != nil else { return }
        let elements = (IOHIDDeviceCopyMatchingElements(
            device, [kIOHIDElementUsagePageKey: 0x07] as CFDictionary,
            IOOptionBits(kIOHIDOptionsTypeNone)
        ) as? [IOHIDElement]) ?? []
        var elementsByKeyCode: [CGKeyCode: [CachedElement]] = [:]
        for element in elements {
            guard let keyCode = PhysicalKeyState.keyCode(forUsage: IOHIDElementGetUsage(element)) else {
                continue
            }
            let emptyValue = IOHIDValueCreateWithIntegerValue(kCFAllocatorDefault, element, 0, 0)
            elementsByKeyCode[keyCode, default: []].append(
                CachedElement(element: element, emptyValue: emptyValue)
            )
        }
        elementsByDevice[device] = elementsByKeyCode
    }

    private func remove(device: IOHIDDevice, reason: String) {
        elementsByDevice.removeValue(forKey: device)
        reset(reason: "\(reason); лишилось інтерфейсів у кеші: \(elementsByDevice.count)")
    }

    private func apply(usage: UInt32, pressed: Bool) {
        guard isOpen else { return }
        state.apply(usage: usage, pressed: pressed)
    }

    private func logStateLoss(reason: String, cleared: Set<UInt32>) {
        guard !cleared.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        defer { lastStateLossLogAt = now }
        if let last = lastStateLossLogAt,
           now - last < Timings.physicalStateLossLogInterval {
            return
        }
        DiagnosticLog.write("фізичний стан клавіш скинуто: \(cleared.count) usage"
                            + " (\(Self.describeUsages(cleared))); причина: \(reason)",
                            to: .engine)
    }

    private static func describeUsages(_ usages: Set<UInt32>) -> String {
        guard !usages.isEmpty else { return "порожньо" }
        return usages.sorted().map { usage in
            let code = PhysicalKeyState.keyCode(forUsage: usage).map(String.init) ?? "?"
            return String(format: "0x%02X", usage) + "→" + code
        }.joined(separator: ", ")
    }
}
