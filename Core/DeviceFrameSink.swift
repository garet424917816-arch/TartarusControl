import Foundation
import IOKit.hid

struct DeviceFrameSink: FrameSink {
    private nonisolated(unsafe) let device: IOHIDDevice

    private let onFailure: @Sendable (IOReturn) -> Void

    private final class FailureSeries: @unchecked Sendable {
        var isFailing = false
    }

    private let failureSeries = FailureSeries()

    init(device: IOHIDDevice, onFailure: @escaping @Sendable (IOReturn) -> Void) {
        self.device = device
        self.onFailure = onFailure
    }

    func deliver(_ frame: Frame) -> Bool {
        guard send(RazerLighting.customFrameMode()) else { return false }
        for report in RazerLighting.frameReports(frame) {
            guard send(report) else { return false }
        }
        failureSeries.isFailing = false
        return true
    }

    private func send(_ report: [UInt8]) -> Bool {
        let result = report.withUnsafeBufferPointer { buffer in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0,
                                 buffer.baseAddress!, RazerProtocol.reportLength)
        }
        guard result == kIOReturnSuccess else {
            if !failureSeries.isFailing {
                failureSeries.isFailing = true
                onFailure(result)
            }
            return false
        }
        return true
    }
}

struct SilentFrameSink: FrameSink {
    func deliver(_ frame: Frame) -> Bool { false }
}
