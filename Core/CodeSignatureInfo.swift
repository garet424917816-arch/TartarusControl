import Foundation
import Security

struct CodeSignatureInfo {
    let identifier: String
    let authority: String
    let isAdHoc: Bool

    static func buildStamp() -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

        guard let executable = Bundle.main.executableURL,
              let modified = try? executable.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else {
            return "v\(version)"
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM HH:mm:ss"
        return String(localized: "v\(version), built \(formatter.string(from: modified))")
    }

    static func current() -> CodeSignatureInfo {
        var codeRef: SecCode?
        guard SecCodeCopySelf([], &codeRef) == errSecSuccess, let codeRef else {
            return CodeSignatureInfo(identifier: String(localized: "unknown"), authority: String(localized: "signature not read"), isAdHoc: true)
        }

        var staticRef: SecStaticCode?
        guard SecCodeCopyStaticCode(codeRef, [], &staticRef) == errSecSuccess, let staticRef else {
            return CodeSignatureInfo(identifier: String(localized: "unknown"), authority: String(localized: "signature not read"), isAdHoc: true)
        }

        var infoRef: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticRef, flags, &infoRef) == errSecSuccess,
              let info = infoRef as? [String: Any] else {
            return CodeSignatureInfo(identifier: String(localized: "unknown"), authority: String(localized: "signature not read"), isAdHoc: true)
        }

        let identifier = info[kSecCodeInfoIdentifier as String] as? String ?? String(localized: "unknown")

        let chain = info[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        guard let leaf = chain.first else {
            return CodeSignatureInfo(identifier: identifier, authority: String(localized: "ad-hoc (unstable)"), isAdHoc: true)
        }

        let name = (SecCertificateCopySubjectSummary(leaf) as String?) ?? String(localized: "certificate without a name")
        return CodeSignatureInfo(identifier: identifier, authority: name, isAdHoc: false)
    }
}
