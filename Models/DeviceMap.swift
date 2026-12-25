import CoreGraphics
import Foundation

struct DeviceMap: Decodable {
    static let supportedVersion = 4

    let version: Int
    let device: Device
    let keys: [Key]

    let image: ImageInfo

    let layout: LayoutBox

    let regions: [Region]

    let sidePanel: SidePanel

    let leds: [LED]?

    struct LED: Decodable {
        let name: String
        let row: Int
        let column: Int
    }

    struct Device: Decodable {
        let name: String
        let vendorId: Int
        let productId: Int
    }

    struct ImageInfo: Decodable {
        let file: String
        let width: Double
        let height: Double

        var size: CGSize { CGSize(width: width, height: height) }
    }

    struct LayoutBox: Decodable {
        let width: Double
        let height: Double

        let deviceBox: Box

        var size: CGSize { CGSize(width: width, height: height) }

        struct Box: Decodable {
            let x: Double
            let y: Double
            let width: Double
            let height: Double

            var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
        }
    }

    struct SidePanel: Decodable {
        let wheelImage: String
        let dpadImage: String
    }

    struct Region: Decodable {
        let name: String
        let path: String

        let outline: CGPath

        private enum CodingKeys: String, CodingKey { case name, path }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decode(String.self, forKey: .name)
            path = try container.decode(String.self, forKey: .path)
            do {
                outline = try SVGPath.parse(path)
            } catch {
                throw DecodingError.dataCorruptedError(
                    forKey: .path, in: container,
                    debugDescription: "область \"\(name)\": \(error.localizedDescription)"
                )
            }
        }
    }

    enum Slot: String, Decodable {
        case up, down, left, right, click
    }

    enum Column: String, Decodable {
        case left, right
    }

    enum Group: String, Decodable, CaseIterable {
        case keypad, dpad, other

        var title: String {
            switch self {
            case .keypad: return String(localized: "KEYS")
            case .dpad: return "D-PAD"
            case .other: return String(localized: "OTHER")
            }
        }
    }

    struct Key: Decodable {
        let name: String
        let label: String
        let group: Group
        let column: Column
        let type: String
        let hint: String
        let region: String?
        let slot: Slot?
        let trigger: Trigger
    }

    enum Trigger: Decodable, Equatable {
        case key(keyCode: CGKeyCode)
        case modifier(keyCode: CGKeyCode)
        case wheel(direction: Int)
        case mouseButton(number: Int, hidButtonMask: UInt8)

        private enum CodingKeys: String, CodingKey {
            case type, keyCode, direction, buttonNumber, hidButtonMask
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let type = try container.decode(String.self, forKey: .type)

            switch type {
            case "key":
                self = .key(keyCode: try Trigger.keyCode(from: container))
            case "modifier":
                self = .modifier(keyCode: try Trigger.keyCode(from: container))
            case "wheel":
                self = .wheel(direction: try container.decode(Int.self, forKey: .direction))
            case "mouseButton":
                self = .mouseButton(
                    number: try container.decode(Int.self, forKey: .buttonNumber),
                    hidButtonMask: try Trigger.buttonMask(from: container)
                )
            default:
                throw DecodingError.dataCorruptedError(
                    forKey: .type, in: container,
                    debugDescription: "невідомий тип тригера \"\(type)\""
                )
            }
        }

        private static func keyCode(
            from container: KeyedDecodingContainer<CodingKeys>
        ) throws -> CGKeyCode {
            let raw = try container.decode(Int.self, forKey: .keyCode)
            guard let code = CGKeyCode(exactly: raw) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .keyCode, in: container,
                    debugDescription: "keyCode \(raw) поза діапазоном "
                        + "\(CGKeyCode.min)...\(CGKeyCode.max)"
                )
            }
            return code
        }

        private static func buttonMask(
            from container: KeyedDecodingContainer<CodingKeys>
        ) throws -> UInt8 {
            let raw = try container.decodeIfPresent(Int.self, forKey: .hidButtonMask) ?? 0
            guard let mask = UInt8(exactly: raw) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .hidButtonMask, in: container,
                    debugDescription: "hidButtonMask \(raw) поза діапазоном "
                        + "\(UInt8.min)...\(UInt8.max)"
                )
            }
            return mask
        }

        var needsMouseInterface: Bool {
            if case .mouseButton = self { return true }
            return false
        }
    }

    var byKeyCode: [CGKeyCode: Key] {
        var result: [CGKeyCode: Key] = [:]
        for key in keys {
            switch key.trigger {
            case .key(let code), .modifier(let code):
                result[code] = key
            default:
                continue
            }
        }
        return result
    }

    var byWheelDirection: [Int: Key] {
        var result: [Int: Key] = [:]
        for key in keys {
            if case .wheel(let direction) = key.trigger {
                result[direction > 0 ? 1 : -1] = key
            }
        }
        return result
    }

    var regionByName: [String: Region] {
        Dictionary(uniqueKeysWithValues: regions.map { ($0.name, $0) })
    }

    func keys(in group: Group) -> [Key] {
        keys.filter { $0.group == group }
    }

    func keys(in group: Group, column: Column) -> [Key] {
        keys.filter { $0.group == group && $0.column == column }
    }

    func key(named name: String) -> Key? {
        keys.first { $0.name == name }
    }

    func key(group: Group, slot: Slot) -> Key? {
        keys.first { $0.group == group && $0.slot == slot }
    }

    func region(for key: Key) -> Region? {
        guard let name = key.region else { return nil }
        return regions.first { $0.name == name }
    }

    func keys(in region: Region) -> [Key] {
        keys.filter { $0.region == region.name }
    }

    var ledByName: [String: LED] {
        Dictionary(uniqueKeysWithValues: (leds ?? []).map { ($0.name, $0) })
    }

    var byMouseButtonMask: [UInt8: Key] {
        var result: [UInt8: Key] = [:]
        for key in keys {
            if case .mouseButton(_, let mask) = key.trigger, mask != 0 {
                result[mask] = key
            }
        }
        return result
    }

    enum LoadError: LocalizedError {
        case notFound(String)
        case malformed(String)
        case wrongVersion(Int)

        var errorDescription: String? {
            switch self {
            case .notFound(let path): return String(localized: "device-map.json not found: \(path)")
            case .malformed(let reason): return String(localized: "device-map.json is damaged: \(reason)")
            case .wrongVersion(let version):
                return String(localized: "device-map.json is version \(version), but the app understands version \(DeviceMap.supportedVersion). The bundle probably contains an old map.")
            }
        }
    }

    static func load() throws -> DeviceMap {
        var candidates: [URL] = []
        if let bundled = Bundle.main.url(forResource: "device-map", withExtension: "json") {
            candidates.append(bundled)
        }
        candidates.append(URL(fileURLWithPath: "Models/device-map.json"))
        candidates.append(
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .appendingPathComponent("Models/device-map.json")
        )

        guard let url = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw LoadError.notFound(candidates.map(\.path).joined(separator: ", "))
        }

        let map: DeviceMap
        do {
            let data = try Data(contentsOf: url)
            map = try JSONDecoder().decode(DeviceMap.self, from: data)
        } catch let error as DecodingError {
            throw LoadError.malformed(String(describing: error))
        }

        guard map.version == Self.supportedVersion else {
            throw LoadError.wrongVersion(map.version)
        }
        return map
    }

    func imageURL() -> URL? { Self.imageURL(image.file) }

    static func imageURL(_ file: String) -> URL? {
        let name = (file as NSString).deletingPathExtension
        let ext = (file as NSString).pathExtension
        var candidates: [URL] = []
        if let bundled = Bundle.main.url(forResource: name, withExtension: ext) {
            candidates.append(bundled)
        }
        candidates.append(URL(fileURLWithPath: "Resources/\(file)"))
        candidates.append(
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/\(file)")
        )
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}

extension DeviceMap.Key {
    private enum CodingKeys: String, CodingKey {
        case name, label, group, column, type, hint, region, slot, trigger
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        label = Self.localized(try container.decode(String.self, forKey: .label))
        group = try container.decode(DeviceMap.Group.self, forKey: .group)
        column = try container.decode(DeviceMap.Column.self, forKey: .column)
        type = try container.decode(String.self, forKey: .type)
        hint = Self.localized(try container.decode(String.self, forKey: .hint))
        region = try container.decodeIfPresent(String.self, forKey: .region)
        slot = try container.decodeIfPresent(DeviceMap.Slot.self, forKey: .slot)
        trigger = try container.decode(DeviceMap.Trigger.self, forKey: .trigger)
    }

    private static func localized(_ text: String) -> String {
        Bundle.main.localizedString(forKey: text, value: text, table: "DeviceMap")
    }
}
