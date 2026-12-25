import Foundation

struct UsbControlRequest: Equatable {
    let bmRequestType: UInt8
    let bRequest: UInt8
    let wValue: UInt16
    let wIndex: UInt16
    let wLength: UInt16
}

enum UsbHidRequest {
    private static let directionHostToDevice: UInt8 = 0x00
    private static let directionDeviceToHost: UInt8 = 0x80
    private static let typeClass: UInt8 = 0x20
    private static let recipientInterface: UInt8 = 0x01

    private static let requestSetReport: UInt8 = 0x09
    private static let requestGetReport: UInt8 = 0x01

    private static let reportTypeFeature: UInt16 = 0x03

    static func setFeatureReport(interface: UInt8, reportID: UInt8 = 0, length: Int) -> UsbControlRequest {
        UsbControlRequest(
            bmRequestType: directionHostToDevice | typeClass | recipientInterface,
            bRequest: requestSetReport,
            wValue: (reportTypeFeature << 8) | UInt16(reportID),
            wIndex: UInt16(interface),
            wLength: UInt16(length))
    }

    static func getFeatureReport(interface: UInt8, reportID: UInt8 = 0, length: Int) -> UsbControlRequest {
        UsbControlRequest(
            bmRequestType: directionDeviceToHost | typeClass | recipientInterface,
            bRequest: requestGetReport,
            wValue: (reportTypeFeature << 8) | UInt16(reportID),
            wIndex: UInt16(interface),
            wLength: UInt16(length))
    }
}
