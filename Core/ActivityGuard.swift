import Foundation

final class ActivityGuard {
    private var token: NSObjectProtocol?
    private let reason = "Tartarus HID engine must keep receiving input reports"

    var isActive: Bool { token != nil }

    func begin() {
        guard token == nil else { return }
        token = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: reason
        )
    }

    func end() {
        guard let token else { return }
        ProcessInfo.processInfo.endActivity(token)
        self.token = nil
    }

    deinit { end() }
}
