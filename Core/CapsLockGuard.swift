import Foundation
import IOKit
import IOKit.hidsystem

enum CapsLockGuard {
    static var isOn: Bool {
        withConnection { connect in
            var state = false
            IOHIDGetModifierLockState(connect, Int32(kIOHIDCapsLockState), &state)
            return state
        } ?? false
    }

    static func turnOffIfNeeded() {
        guard isOn else { return }
        _ = withConnection { connect in
            IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), false)
            return true
        }
    }

    private static func withConnection<T>(_ body: (io_connect_t) -> T) -> T? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,
                                                  IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else {
            return nil
        }
        defer { IOServiceClose(connect) }

        return body(connect)
    }
}
