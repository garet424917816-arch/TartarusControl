import AppKit
import Foundation

@MainActor
final class AppActivationWatcher: ObservableObject {
    @Published private(set) var bundleId: String?
    @Published private(set) var localizedName: String?

    @Published private(set) var bundlePath: String?

    @Published private(set) var lastIgnored: String?

    var windowTitle: String? { windowTitleWatcher.title }

    private var frontmostPID: pid_t?

    private let windowTitleWatcher = WindowTitleWatcher()

    private var windowTitleProfiles: [Profile] = []

    private var isWindowTitleWatchSuspended = false

    var onChange: ((String?) -> Void)?

    var onChangeForLighting: ((String?) -> Void)?

    private(set) var pendingAppActivation = false

    private nonisolated(unsafe) var observer: NSObjectProtocol?
    private var pendingSwitch: DispatchWorkItem?
    private var pendingLighting: DispatchWorkItem?

    private static let ignoredBundleIds: Set<String> = [
        "com.apple.Spotlight",
        "com.apple.notificationcenterui",
        "com.apple.controlcenter",
        "com.apple.dock",
        "com.apple.systemuiserver",
        "com.apple.WindowManager",
        "com.apple.loginwindow",
        "com.apple.SecurityAgent",
        "com.apple.ScreenSaver.Engine",
        "com.apple.Siri",
        "com.apple.CoreLocationAgent",
        "com.apple.UserNotificationCenter",
    ]

    func start() {
        guard observer == nil else { return }

        windowTitleWatcher.onTitleChanged = { [weak self] in
            self?.handleWindowTitleChange()
        }

        adopt(NSWorkspace.shared.frontmostApplication, notify: false)

        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.adopt(app, notify: true) }
        }
    }

    func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observer = nil
        windowTitleWatcher.detach()
        pendingSwitch?.cancel()
        pendingLighting?.cancel()
        pendingSwitch = nil
        pendingLighting = nil
        pendingAppActivation = false
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    private func adopt(_ app: NSRunningApplication?, notify: Bool) {
        guard let app, let identifier = app.bundleIdentifier else { return }

        if let reason = Self.ignoreReason(for: app, identifier: identifier) {
            lastIgnored = "\(app.localizedName ?? identifier) - \(reason)"
            log("пропущено \(identifier) - \(reason), лишається \(bundleId ?? "нічого")")
            return
        }

        let path = app.bundleURL?.standardizedFileURL.path

        guard identifier != bundleId || path != bundlePath
                || app.processIdentifier != frontmostPID else { return }
        bundleId = identifier
        bundlePath = path
        frontmostPID = app.processIdentifier
        localizedName = app.localizedName
        lastIgnored = nil

        windowTitleWatcher.forgetFailure()
        reevaluateWindowTitleWatch()

        let folder = path.map { URL(fileURLWithPath: $0).deletingLastPathComponent().lastPathComponent }
        let where_ = folder.map { " (\($0))" } ?? ""

        guard notify else {
            log("старт: попереду \(identifier)\(where_)")
            return
        }
        log("фокус → \(identifier)\(where_)")
        pendingAppActivation = true
        scheduleSwitch(to: identifier)
    }

    static func isSignificant(_ app: NSRunningApplication) -> Bool {
        guard let identifier = app.bundleIdentifier else { return false }
        return ignoreReason(for: app, identifier: identifier) == nil
    }

    static var ownBundleIdentifiers: Set<String> {
        let suffix = ".window"
        guard let identifier = Bundle.main.bundleIdentifier else { return [] }
        if identifier.hasSuffix(suffix) {
            return [identifier, String(identifier.dropLast(suffix.count))]
        }
        return [identifier, identifier + suffix]
    }

    private static func ignoreReason(for app: NSRunningApplication, identifier: String) -> String? {
        if Self.ownBundleIdentifiers.contains(identifier) { return "це ми самі" }
        if Self.ignoredBundleIds.contains(identifier) { return "системна панель" }

        switch app.activationPolicy {
        case .regular: return nil
        case .accessory: return "фоновий застосунок"
        case .prohibited: return "не для користувача"
        @unknown default: return "невідома політика активації"
        }
    }

    func updateWindowTitleProfiles(_ profiles: [Profile]) {
        windowTitleProfiles = profiles
        reevaluateWindowTitleWatch()
    }

    func setWindowTitleWatchSuspended(_ suspended: Bool) {
        guard isWindowTitleWatchSuspended != suspended else { return }
        isWindowTitleWatchSuspended = suspended
        reevaluateWindowTitleWatch()
    }

    private func reevaluateWindowTitleWatch() {
        let needed = !isWindowTitleWatchSuspended
            && windowTitleProfiles.contains { profile in
                profile.windowTitleRule != nil
                    && profile.matchesApplication(bundleId: bundleId, path: bundlePath)
            }

        guard needed, let pid = frontmostPID else {
            windowTitleWatcher.detach()
            return
        }
        windowTitleWatcher.watch(pid: pid)
    }

    private func handleWindowTitleChange() {
        guard !isWindowTitleWatchSuspended else { return }
        scheduleSwitch(to: bundleId ?? "")
    }

    private func log(_ message: String) {
        DiagnosticLog.write(message, to: .activation)
    }

    private func scheduleSwitch(to identifier: String) {
        pendingSwitch?.cancel()
        pendingLighting?.cancel()

        let bindings = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.onChange?(identifier)
            self.pendingAppActivation = false
        }
        let lighting = DispatchWorkItem { [weak self] in self?.onChangeForLighting?(identifier) }
        pendingSwitch = bindings
        pendingLighting = lighting

        DispatchQueue.main.asyncAfter(deadline: .now() + Timings.profileSwitchDebounce,
                                      execute: bindings)
        DispatchQueue.main.asyncAfter(deadline: .now() + Timings.lightingApplyDelay,
                                      execute: lighting)
    }
}
