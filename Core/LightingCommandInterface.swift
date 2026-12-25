import Foundation
import IOKit
import IOKit.hid

enum LightingCommandInterface {
    private static let registryWalkLimit = 8

    static let usbInterfaceClassName = "IOUSBHostInterface"
    static let usbDeviceClassName = "IOUSBHostDevice"

    static func find(vendorID: Int, productID: Int) -> IOHIDDevice? {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey as String: vendorID,
            kIOHIDProductIDKey as String: productID,
        ] as CFDictionary)

        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return nil }
        return devices.first { device in
            let size = IOHIDDeviceGetProperty(device, kIOHIDMaxFeatureReportSizeKey as CFString) as? Int ?? 0
            return size >= RazerProtocol.reportLength
        }
    }

    static func ancestor(of service: io_service_t, conformingTo className: String) -> io_service_t {
        var current = service
        var ownsCurrent = false
        for _ in 0..<registryWalkLimit {
            var parent: io_service_t = 0
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == kIOReturnSuccess,
                  parent != 0 else { break }
            if ownsCurrent { IOObjectRelease(current) }
            current = parent
            ownsCurrent = true
            if IOObjectConformsTo(current, className) != 0 {
                return current
            }
        }
        if ownsCurrent { IOObjectRelease(current) }
        return 0
    }

    static func interfaceService(hidService: io_service_t) -> io_service_t {
        ancestor(of: hidService, conformingTo: usbInterfaceClassName)
    }

    static func interfaceNumber(of node: io_service_t) -> UInt8? {
        guard let value = IORegistryEntryCreateCFProperty(node, "bInterfaceNumber" as CFString,
                                                          kCFAllocatorDefault, 0) else { return nil }
        let property = value.takeRetainedValue()
        guard CFGetTypeID(property) == CFNumberGetTypeID() else { return nil }
        var number: Int32 = 0
        CFNumberGetValue((property as! CFNumber), .sInt32Type, &number)
        guard (0...Int32(UInt8.max)).contains(number) else { return nil }
        return UInt8(number)
    }
}
