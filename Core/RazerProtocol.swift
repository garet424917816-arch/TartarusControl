import Foundation

enum FirmwareReply: Equatable, Sendable {
    case success
    case failure(reason: String)
}

enum RazerProtocol {
    static let vendorID = 0x1532
    static let productID = 0x022B

    static let reportLength = 90

    static let transactionID: UInt8 = 0x1F

    static func buildReport(commandClass: UInt8,
                            commandID: UInt8,
                            dataSize: UInt8,
                            arguments: [UInt8] = [],
                            transactionID: UInt8 = RazerProtocol.transactionID) -> [UInt8] {
        var report = [UInt8](repeating: 0, count: reportLength)
        report[1] = transactionID
        report[5] = dataSize
        report[6] = commandClass
        report[7] = commandID

        for (offset, byte) in arguments.enumerated() where offset < 80 {
            report[8 + offset] = byte
        }

        var crc: UInt8 = 0
        for index in 2..<88 { crc ^= report[index] }
        report[88] = crc

        return report
    }

    enum Status: UInt8 {
        case new = 0x00
        case busy = 0x01
        case success = 0x02
        case failure = 0x03
        case timeout = 0x04
        case notSupported = 0x05

        var describe: String {
            switch self {
            case .new: return String(localized: "new command, the firmware has not processed it")
            case .busy: return String(localized: "busy")
            case .success: return String(localized: "success")
            case .failure: return String(localized: "failure")
            case .timeout: return String(localized: "timeout")
            case .notSupported: return String(localized: "not supported")
            }
        }
    }

    static func describeStatus(_ raw: UInt8) -> String {
        let code = String(format: "0x%02X", raw)
        guard let status = Status(rawValue: raw) else { return String(localized: "\(code): unknown status") }
        return "\(code) - \(status.describe)"
    }

    static func firmwareReply(_ response: [UInt8]?) -> FirmwareReply {
        guard let response, let raw = response.first else {
            return .failure(reason: String(localized: "the firmware response could not be read"))
        }
        guard let status = Status(rawValue: raw) else {
            return .failure(reason: String(localized: "the firmware returned an unknown status \(describeStatus(raw))"))
        }
        switch status {
        case .success, .busy:
            return .success
        case .new, .failure, .timeout, .notSupported:
            return .failure(reason: String(localized: "the firmware refused: \(describeStatus(raw))"))
        }
    }
}

enum RazerLighting {
    static let commandClass: UInt8 = 0x0F

    static let effectID: UInt8 = 0x02
    static let frameID: UInt8 = 0x03
    static let setBrightnessID: UInt8 = 0x04
    static let getBrightnessID: UInt8 = 0x84

    static let varStore: UInt8 = 0x01
    static let noStore: UInt8 = 0x00

    static let zeroLED: UInt8 = 0x00
    static let backlightLED: UInt8 = 0x05

    static let matrixRows = 4
    static let matrixColumns = 6

    enum Effect: UInt8 {
        case none = 0x00
        case staticColor = 0x01
        case breathing = 0x02
        case spectrum = 0x03
        case wave = 0x04
        case reactive = 0x05
        case starlight = 0x07
        case customFrame = 0x08

        case fire = 0x09
    }

    static let reactiveFastest: UInt8 = 0x01
    static let reactiveSlowest: UInt8 = 0x04
    static let starlightFastest: UInt8 = 0x01
    static let starlightSlowest: UInt8 = 0x03

    static let fireDefaultRate: UInt8 = 90

    static let frameDataSize: UInt8 = 0x47

    private static func effectReport(_ effect: Effect,
                                     dataSize: UInt8,
                                     storage: UInt8 = varStore,
                                     extra: (inout [UInt8]) -> Void = { _ in }) -> [UInt8] {
        var arguments = [UInt8](repeating: 0, count: Int(dataSize))
        arguments[0] = storage
        arguments[1] = backlightLED
        arguments[2] = effect.rawValue
        extra(&arguments)
        return RazerProtocol.buildReport(commandClass: commandClass,
                                         commandID: effectID,
                                         dataSize: dataSize,
                                         arguments: arguments)
    }

    static func off(storage: UInt8 = varStore) -> [UInt8] {
        effectReport(.none, dataSize: 0x06, storage: storage)
    }

    static func spectrum(storage: UInt8 = varStore) -> [UInt8] {
        effectReport(.spectrum, dataSize: 0x06, storage: storage)
    }

    static func staticColor(red: UInt8, green: UInt8, blue: UInt8,
                            storage: UInt8 = varStore) -> [UInt8] {
        effectReport(.staticColor, dataSize: 0x09, storage: storage) { arguments in
            arguments[5] = 0x01
            arguments[6] = red
            arguments[7] = green
            arguments[8] = blue
        }
    }

    static func breathing(red: UInt8, green: UInt8, blue: UInt8,
                          storage: UInt8 = varStore) -> [UInt8] {
        effectReport(.breathing, dataSize: 0x09, storage: storage) { arguments in
            arguments[3] = 0x01
            arguments[5] = 0x01
            arguments[6] = red
            arguments[7] = green
            arguments[8] = blue
        }
    }

    static func breathingDual(first: (r: UInt8, g: UInt8, b: UInt8),
                              second: (r: UInt8, g: UInt8, b: UInt8),
                              storage: UInt8 = varStore) -> [UInt8] {
        effectReport(.breathing, dataSize: 0x0C, storage: storage) { arguments in
            arguments[3] = 0x02
            arguments[5] = 0x02
            arguments[6] = first.r
            arguments[7] = first.g
            arguments[8] = first.b
            arguments[9] = second.r
            arguments[10] = second.g
            arguments[11] = second.b
        }
    }

    static func breathingRandom(storage: UInt8 = varStore) -> [UInt8] {
        effectReport(.breathing, dataSize: 0x06, storage: storage)
    }

    static func reactive(speed: UInt8, red: UInt8, green: UInt8, blue: UInt8,
                         storage: UInt8 = varStore) -> [UInt8] {
        effectReport(.reactive, dataSize: 0x09, storage: storage) { arguments in
            arguments[4] = min(max(speed, reactiveFastest), reactiveSlowest)
            arguments[5] = 0x01
            arguments[6] = red
            arguments[7] = green
            arguments[8] = blue
        }
    }

    static func starlight(speed: UInt8,
                          colors: [(r: UInt8, g: UInt8, b: UInt8)],
                          storage: UInt8 = varStore) -> [UInt8] {
        let colors = Array(colors.prefix(2))
        let dataSize: UInt8 = colors.isEmpty ? 0x06 : (colors.count == 1 ? 0x09 : 0x0C)
        return effectReport(.starlight, dataSize: dataSize, storage: storage) { arguments in
            arguments[4] = min(max(speed, starlightFastest), starlightSlowest)
            guard !colors.isEmpty else { return }
            arguments[5] = UInt8(colors.count)
            for (index, color) in colors.enumerated() {
                arguments[6 + index * 3] = color.r
                arguments[7 + index * 3] = color.g
                arguments[8 + index * 3] = color.b
            }
        }
    }

    static func fire(rate: UInt8 = fireDefaultRate,
                     flags: UInt8 = 0,
                     led: UInt8 = backlightLED,
                     storage: UInt8 = noStore) -> [UInt8] {
        effectReport(.fire, dataSize: 0x09, storage: storage) { arguments in
            arguments[1] = led
            arguments[3] = flags
            arguments[4] = rate
        }
    }

    static func customFrameMode() -> [UInt8] {
        var arguments = [UInt8](repeating: 0, count: 0x0C)
        arguments[2] = Effect.customFrame.rawValue
        return RazerProtocol.buildReport(commandClass: commandClass,
                                         commandID: effectID,
                                         dataSize: 0x0C,
                                         arguments: arguments)
    }

    static func frame(row: UInt8, startColumn: UInt8, stopColumn: UInt8,
                      colors: [(r: UInt8, g: UInt8, b: UInt8)]) -> [UInt8] {
        var arguments = [UInt8](repeating: 0, count: Int(frameDataSize))
        arguments[2] = row
        arguments[3] = startColumn
        arguments[4] = stopColumn
        for (index, color) in colors.enumerated() {
            let base = 5 + index * 3
            guard base + 2 < arguments.count else { break }
            arguments[base] = color.r
            arguments[base + 1] = color.g
            arguments[base + 2] = color.b
        }
        return RazerProtocol.buildReport(commandClass: commandClass,
                                         commandID: frameID,
                                         dataSize: frameDataSize,
                                         arguments: arguments)
    }

    static func wave(direction: UInt8, speed: UInt8, storage: UInt8 = varStore) -> [UInt8] {
        effectReport(.wave, dataSize: 0x06, storage: storage) { arguments in
            arguments[3] = direction
            arguments[4] = speed
        }
    }

    static func frameReports(_ frame: Frame) -> [[UInt8]] {
        (0..<Frame.rows).map { row in
            let colors = (0..<Frame.columns).map { column -> (r: UInt8, g: UInt8, b: UInt8) in
                let color = frame[row, column]
                return (color.red, color.green, color.blue)
            }
            return self.frame(row: UInt8(row),
                              startColumn: 0,
                              stopColumn: UInt8(Frame.columns - 1),
                              colors: colors)
        }
    }

    static func setBrightness(_ value: UInt8, storage: UInt8 = varStore) -> [UInt8] {
        RazerProtocol.buildReport(commandClass: commandClass,
                                  commandID: setBrightnessID,
                                  dataSize: 0x03,
                                  arguments: [storage, zeroLED, value])
    }

    static func getBrightness(storage: UInt8 = varStore) -> [UInt8] {
        RazerProtocol.buildReport(commandClass: commandClass,
                                  commandID: getBrightnessID,
                                  dataSize: 0x03,
                                  arguments: [storage, zeroLED])
    }

    static func brightness(fromResponse response: [UInt8]) -> UInt8? {
        guard response.count >= 11 else { return nil }
        guard case .success = RazerProtocol.firmwareReply(response) else { return nil }
        return response[10]
    }
}
