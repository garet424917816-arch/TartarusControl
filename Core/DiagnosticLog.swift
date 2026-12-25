import Foundation

enum DiagnosticLog {
    enum Journal: String, CaseIterable {
        case profiles
        case activation
        case engine

        var fileName: String { "\(rawValue).log" }
    }

    static var directory: URL {
        overriddenDirectory ?? ProfileStore.defaultFileURL.deletingLastPathComponent()
    }

    private static var overriddenDirectory: URL? {
        guard let raw = getenv("TARTARUS_LOG_DIR"),
              let path = String(validatingCString: raw),
              !path.isEmpty
        else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static func url(of journal: Journal) -> URL {
        directory.appendingPathComponent(journal.fileName)
    }

    static let rotateAtBytes = 512 * 1024

    static let keptGenerations = 1

    private static func previousURL(of url: URL) -> URL {
        url.appendingPathExtension("\(keptGenerations)")
    }

    private static let queue = DispatchQueue(label: "photo.redkov.TartarusControl.log",
                                             qos: .utility)

    static func write(_ message: String, to journal: Journal) {
        write(message, to: url(of: journal))
    }

    static func write(_ message: String, to url: URL) {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        let stamp = formatter.string(from: Date())
        let pid = ProcessInfo.processInfo.processIdentifier
        let line = "\(stamp) [pid \(pid)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        queue.async { append(data, to: url) }
    }

    static func flush() {
        queue.sync {}
    }

    private static func append(_ data: Data, to url: URL) {
        rotateIfNeeded(url)

        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try? data.write(to: url)
        }
    }

    private static func rotateIfNeeded(_ url: URL) {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        guard let size = attributes?[.size] as? Int, size >= rotateAtBytes else { return }

        let previous = previousURL(of: url)
        try? FileManager.default.removeItem(at: previous)
        try? FileManager.default.moveItem(at: url, to: previous)
    }
}
