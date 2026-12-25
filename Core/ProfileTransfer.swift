import Foundation

enum ProfileTransfer {
    static let fileExtension = "json"

    static func suggestedFileName(for profileName: String) -> String {
        let clean = profileName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(clean.isEmpty ? String(localized: "profile") : clean).\(fileExtension)"
    }

    struct ReadResult {
        let profiles: [Profile]
        let legacyRippleProfileNames: [String]
    }

    static func read(from url: URL) throws -> ReadResult {
        let file = try ProfileStore.decode(Data(contentsOf: url))
        return ReadResult(profiles: file.profiles,
                          legacyRippleProfileNames: file.legacyRippleProfileNames)
    }

    static func write(_ profiles: [Profile], to url: URL) throws {
        let file = ProfileStoreFile(profiles: profiles)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(file).write(to: url, options: .atomic)
    }
}
