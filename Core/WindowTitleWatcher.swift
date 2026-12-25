import AppKit
import ApplicationServices
import Foundation

@MainActor
final class WindowTitleWatcher {
    private(set) var title: String?

    private nonisolated(unsafe) var watchedPID: pid_t?

    private var failedPID: pid_t?

    private var pendingRechecks: [Task<Void, Never>] = []

    private var pendingWatchRetries: [Task<Void, Never>] = []

    private nonisolated static let notifications: [String] = [
        kAXFocusedWindowChangedNotification,
        kAXWindowCreatedNotification,
    ]

    var onTitleChanged: (() -> Void)?

    private nonisolated(unsafe) var observer: AXObserver?
    private nonisolated(unsafe) var application: AXUIElement?

    deinit {
        removeObserver()
    }

    func watch(pid: pid_t) {
        if watchedPID == pid, observer != nil { return }
        if failedPID == pid { return }
        if retryPID == pid, !pendingWatchRetries.isEmpty { return }
        detach()
        if !attach(pid: pid) { scheduleWatchRetries(pid: pid) }
    }

    private var retryPID: pid_t?

    private func scheduleWatchRetries(pid: pid_t) {
        retryPID = pid
        let start = ContinuousClock.now
        let delays = Timings.windowTitleInitialRetryDelays
        for (index, delay) in delays.enumerated() {
            let isLast = index == delays.count - 1
            let task = Task { @MainActor [weak self] in
                try? await Task.sleep(until: start + .seconds(delay), clock: .continuous)
                guard !Task.isCancelled, let self, self.observer == nil else { return }
                if self.attach(pid: pid) {
                    self.cancelWatchRetries()
                    self.onTitleChanged?()
                } else if isLast {
                    self.failedPID = pid
                    self.retryPID = nil
                }
            }
            pendingWatchRetries.append(task)
        }
    }

    private func cancelWatchRetries() {
        for task in pendingWatchRetries { task.cancel() }
        pendingWatchRetries.removeAll()
        retryPID = nil
    }

    private func attach(pid: pid_t) -> Bool {
        var created: AXObserver?
        let createStatus = AXObserverCreate(pid, windowTitleObserverCallback, &created)
        guard createStatus == .success, let created else {
            log("AXObserver не створився для pid \(pid): \(createStatus.rawValue)")
            return false
        }

        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Float(Timings.windowTitleMessagingTimeout))

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var added = AXError.success
        for name in Self.notifications where added == .success {
            added = AXObserverAddNotification(created, app, name as CFString, refcon)
        }
        guard added == .success else {
            for name in Self.notifications {
                AXObserverRemoveNotification(created, app, name as CFString)
            }
            log("AX-нотифікація не додалась для pid \(pid): \(added.rawValue)")
            return false
        }

        CFRunLoopAddSource(CFRunLoopGetMain(),
                           AXObserverGetRunLoopSource(created),
                           .commonModes)

        observer = created
        application = app
        watchedPID = pid
        title = focusedTitle()
        if title == nil { scheduleRechecks(untilFirstTitle: true) }
        return true
    }

    func forgetFailure() {
        failedPID = nil
    }

    func detach() {
        cancelRechecks()
        cancelWatchRetries()
        removeObserver()
        title = nil
    }

    func focusedWindowChanged() {
        refreshTitle()
        scheduleRechecks()
    }

    private func refreshTitle() {
        guard observer != nil else { return }
        let next = focusedTitle()
        guard next != title else { return }
        title = next
        log("вікно у фокусі → \(next ?? "назва невідома")")
        onTitleChanged?()
    }

    private func scheduleRechecks(untilFirstTitle: Bool = false) {
        cancelRechecks()
        let start = ContinuousClock.now
        let delays = untilFirstTitle ? Timings.windowTitleInitialRetryDelays : Timings.windowTitleRecheckDelays
        for delay in delays {
            let task = Task { @MainActor [weak self] in
                try? await Task.sleep(until: start + .seconds(delay), clock: .continuous)
                guard !Task.isCancelled, let self else { return }
                self.refreshTitle()
                if untilFirstTitle, !Task.isCancelled, self.title != nil { self.cancelRechecks() }
            }
            pendingRechecks.append(task)
        }
    }

    private func cancelRechecks() {
        for task in pendingRechecks { task.cancel() }
        pendingRechecks.removeAll()
    }

    private func focusedTitle() -> String? {
        guard let application else { return nil }
        var focused: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(application,
                                                   kAXFocusedWindowAttribute as CFString,
                                                   &focused)
        guard status == .success,
              let focused,
              CFGetTypeID(focused) == AXUIElementGetTypeID() else {
            return nil
        }
        return Self.title(of: focused as! AXUIElement)
    }

    private nonisolated static func title(of window: AXUIElement) -> String? {
        AXUIElementSetMessagingTimeout(window, Float(Timings.windowTitleMessagingTimeout))
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &value)
                == .success,
              let title = value as? String,
              !title.isEmpty else {
            return nil
        }
        return title
    }

    nonisolated static func windowTitles(of pid: pid_t) -> [String] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Float(Timings.windowTitleMessagingTimeout))

        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
                == .success,
              let windows = value as? [AXUIElement] else {
            return []
        }

        var seen = Set<String>()
        var result: [String] = []
        for window in windows {
            guard let title = title(of: window),
                  seen.insert(title).inserted else { continue }
            result.append(title)
        }
        return result
    }

    private nonisolated func removeObserver() {
        guard let observer else { return }
        if let application {
            for name in Self.notifications {
                AXObserverRemoveNotification(observer, application, name as CFString)
            }
        }
        CFRunLoopRemoveSource(CFRunLoopGetMain(),
                              AXObserverGetRunLoopSource(observer),
                              .commonModes)
        self.observer = nil
        self.application = nil
        self.watchedPID = nil
    }

    private func log(_ message: String) {
        DiagnosticLog.write(message, to: .activation)
    }
}

private nonisolated func windowTitleObserverCallback(_ observer: AXObserver,
                                                     _ element: AXUIElement,
                                                     _ notification: CFString,
                                                     _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let watcher = Unmanaged<WindowTitleWatcher>.fromOpaque(refcon).takeUnretainedValue()
    MainActor.assumeIsolated {
        watcher.focusedWindowChanged()
    }
}
