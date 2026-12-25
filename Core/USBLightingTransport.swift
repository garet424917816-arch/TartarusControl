import Foundation
import IOKit
import IOKit.hid
import IOUSBHost

struct UsbTransferResult: Equatable, Sendable {
    let status: Int32
    let bytesTransferred: Int
}

protocol UsbControlChannel: AnyObject, Sendable {
    func transfer(_ request: UsbControlRequest, data: inout [UInt8],
                  timeout: TimeInterval) -> UsbTransferResult
}

final class UsbHostControlChannel: UsbControlChannel, @unchecked Sendable {
    private nonisolated(unsafe) let device: IOUSBHostDevice

    private static let directionDeviceToHost: UInt8 = 0x80

    init(device: IOUSBHostDevice) {
        self.device = device
    }

    func transfer(_ request: UsbControlRequest, data: inout [UInt8],
                  timeout: TimeInterval) -> UsbTransferResult {
        var usbRequest = IOUSBDeviceRequest()
        usbRequest.bmRequestType = request.bmRequestType
        usbRequest.bRequest = request.bRequest
        usbRequest.wValue = request.wValue
        usbRequest.wIndex = request.wIndex
        usbRequest.wLength = request.wLength

        var transferred: UInt = 0
        do {
            if request.bmRequestType & Self.directionDeviceToHost != 0 {
                let nsData = NSMutableData(length: Int(request.wLength))
                try device.__send(usbRequest, data: nsData,
                                  bytesTransferred: &transferred,
                                  completionTimeout: timeout)
                if let nsData, nsData.length > 0 {
                    let length = min(nsData.length, data.count)
                    data.withUnsafeMutableBytes { raw in
                        guard let base = raw.baseAddress else { return }
                        nsData.getBytes(base, length: length)
                    }
                }
            } else {
                let length = data.count
                let nsData = data.withUnsafeMutableBufferPointer { buffer -> NSMutableData in
                    NSMutableData(bytes: buffer.baseAddress, length: length)
                }
                try device.__send(usbRequest, data: nsData,
                                  bytesTransferred: &transferred,
                                  completionTimeout: timeout)
            }
            return UsbTransferResult(status: Int32(kIOReturnSuccess),
                                     bytesTransferred: Int(transferred))
        } catch {
            let nsError = error as NSError
            return UsbTransferResult(status: Int32(truncatingIfNeeded: nsError.code),
                                     bytesTransferred: Int(transferred))
        }
    }

    func destroy() {
        device.destroy()
    }

    deinit {
        device.destroy()
    }
}

enum UsbLightingWire {
    static func send(_ report: [UInt8], interface: UInt8,
                     over channel: any UsbControlChannel) -> Result<Void, LightingTransportError> {
        guard report.count == RazerProtocol.reportLength else {
            return .failure(LightingTransportError(
                message: String(localized: "USB lighting report: length \(report.count) instead of \(RazerProtocol.reportLength).")))
        }
        var data = report
        let result = channel.transfer(
            UsbHidRequest.setFeatureReport(interface: interface, reportID: 0,
                                           length: RazerProtocol.reportLength),
            data: &data,
            timeout: Timings.usbControlTimeout)
        guard result.status == Int32(kIOReturnSuccess) else {
            return .failure(LightingTransportError(
                message: String(localized: "USB lighting report failed (\(hex(result.status))).")))
        }
        guard result.bytesTransferred == RazerProtocol.reportLength else {
            return .failure(LightingTransportError(
                message: String(localized: "USB lighting report: short transfer \(result.bytesTransferred)/\(RazerProtocol.reportLength).")))
        }
        return .success(())
    }

    static func read(interface: UInt8,
                     over channel: any UsbControlChannel) -> [UInt8]? {
        var response = [UInt8](repeating: 0, count: RazerProtocol.reportLength)
        let result = channel.transfer(
            UsbHidRequest.getFeatureReport(interface: interface, reportID: 0,
                                           length: RazerProtocol.reportLength),
            data: &response,
            timeout: Timings.usbControlTimeout)
        guard result.status == Int32(kIOReturnSuccess),
              result.bytesTransferred == RazerProtocol.reportLength else { return nil }
        return response
    }

    private static func hex(_ status: Int32) -> String {
        String(format: "0x%08X", UInt32(bitPattern: status))
    }
}

struct USBFrameSink: FrameSink {
    private let channel: any UsbControlChannel
    private let interface: UInt8
    private let onFailure: @Sendable (String) -> Void

    private final class FailureSeries: @unchecked Sendable {
        var isFailing = false
    }

    private let failureSeries = FailureSeries()

    init(channel: any UsbControlChannel, interface: UInt8,
         onFailure: @escaping @Sendable (String) -> Void) {
        self.channel = channel
        self.interface = interface
        self.onFailure = onFailure
    }

    func deliver(_ frame: Frame) -> Bool {
        let frameStart = DispatchTime.now().uptimeNanoseconds

        guard send(RazerLighting.customFrameMode()) else { return false }
        for report in RazerLighting.frameReports(frame) {
            if elapsed(since: frameStart) >= Timings.usbControlTimeout {
                reportFailure(String(localized: "USB lighting frame: frame budget exhausted. The remaining reports of this frame were not sent."))
                return false
            }
            guard send(report) else { return false }
        }
        failureSeries.isFailing = false
        return true
    }

    private func elapsed(since start: UInt64) -> TimeInterval {
        Double(DispatchTime.now().uptimeNanoseconds &- start) / 1_000_000_000
    }

    private func send(_ report: [UInt8]) -> Bool {
        switch UsbLightingWire.send(report, interface: interface, over: channel) {
        case .success:
            return true
        case .failure(let error):
            reportFailure(error.message)
            return false
        }
    }

    private func reportFailure(_ message: String) {
        guard !failureSeries.isFailing else { return }
        failureSeries.isFailing = true
        onFailure(message)
    }
}

final class USBLightingHandle: LightingHandle, @unchecked Sendable {
    let channel: any UsbControlChannel
    let interface: UInt8

    init(channel: any UsbControlChannel, interface: UInt8) {
        self.channel = channel
        self.interface = interface
    }
}

extension USBLightingHandle: CustomStringConvertible {
    var description: String { "USB, інтерфейс \(interface)" }
}

@MainActor
final class USBLightingTransport: LightingTransport {
    private let vendorID: Int
    private let productID: Int

    private var lastCommandResponse: [UInt8]?

    init(vendorID: Int, productID: Int) {
        self.vendorID = vendorID
        self.productID = productID
    }

    func openCommandInterface() -> Result<any LightingHandle, LightingTransportError> {
        lastCommandResponse = nil
        guard let hid = LightingCommandInterface.find(vendorID: vendorID,
                                                      productID: productID) else {
            return .failure(LightingTransportError(
                message: String(localized: "The Tartarus command interface was not found. Is the device disconnected?")))
        }
        let hidService = IOHIDDeviceGetService(hid)
        guard hidService != 0 else {
            return .failure(LightingTransportError(
                message: String(localized: "IOHIDDeviceGetService returned 0. Without the IORegistry service, the interface number cannot be determined.")))
        }
        let interfaceService = LightingCommandInterface.interfaceService(hidService: hidService)
        guard interfaceService != 0 else {
            return .failure(LightingTransportError(
                message: String(localized: "The IOUSBHostInterface node of the command interface was not found in IORegistry.")))
        }
        defer { IOObjectRelease(interfaceService) }
        guard let interfaceNumber = LightingCommandInterface.interfaceNumber(of: interfaceService) else {
            return .failure(LightingTransportError(
                message: String(localized: "IOUSBHostInterface has no bInterfaceNumber, so the wIndex of the USB request cannot be built.")))
        }
        let deviceService = LightingCommandInterface.ancestor(
            of: interfaceService,
            conformingTo: LightingCommandInterface.usbDeviceClassName)
        guard deviceService != 0 else {
            return .failure(LightingTransportError(
                message: String(localized: "The IOUSBHostDevice node of the command interface was not found in IORegistry.")))
        }
        defer { IOObjectRelease(deviceService) }

        do {
            let device = try IOUSBHostDevice(__ioService: deviceService,
                                             options: [],
                                             queue: nil,
                                             interestHandler: nil)
            return .success(USBLightingHandle(
                channel: UsbHostControlChannel(device: device),
                interface: interfaceNumber))
        } catch {
            return .failure(LightingTransportError(message: Self.describeOpenFailure(error)))
        }
    }

    func close(_ handle: any LightingHandle) {
        guard let usb = handle as? USBLightingHandle else { return }
        lastCommandResponse = nil
        (usb.channel as? UsbHostControlChannel)?.destroy()
    }

    func send(_ report: [UInt8], to handle: any LightingHandle)
        -> Result<Void, LightingTransportError> {
        guard let usb = handle as? USBLightingHandle else {
            return .failure(LightingTransportError(message: String(localized: "The lighting command failed.")))
        }
        lastCommandResponse = nil
        switch UsbLightingWire.send(report, interface: usb.interface, over: usb.channel) {
        case .failure(let error):
            return .failure(error)
        case .success:
            break
        }

        let response = readDeviceResponse(from: usb)
        switch RazerProtocol.firmwareReply(response) {
        case .success:
            lastCommandResponse = response
            return .success(())
        case .failure(let reason):
            return .failure(LightingTransportError(message: String(localized: "Lighting: \(reason).")))
        }
    }

    func readResponse(from handle: any LightingHandle) -> [UInt8]? {
        guard let usb = handle as? USBLightingHandle else { return nil }
        if let response = lastCommandResponse {
            lastCommandResponse = nil
            return response
        }
        return readDeviceResponse(from: usb)
    }

    private func readDeviceResponse(from usb: USBLightingHandle) -> [UInt8]? {
        Thread.sleep(forTimeInterval: Timings.lightingResponseDelay)
        return UsbLightingWire.read(interface: usb.interface, over: usb.channel)
    }

    func frameSink(for handle: any LightingHandle,
                   onFailure: @escaping @Sendable (String) -> Void) -> any FrameSink {
        guard let usb = handle as? USBLightingHandle else {
            return SilentFrameSink()
        }
        return USBFrameSink(channel: usb.channel, interface: usb.interface, onFailure: onFailure)
    }

    private static func describeOpenFailure(_ error: Error) -> String {
        let nsError = error as NSError
        let code = Int32(truncatingIfNeeded: nsError.code)
        let hex = String(format: "0x%08X", UInt32(bitPattern: code))
        return String(localized: "Could not open the Tartarus USB layer (\(nsError.domain) \(nsError.code), \(hex)). The device is disconnected or another client already holds it.")
    }
}
