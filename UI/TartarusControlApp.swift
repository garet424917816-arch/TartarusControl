import AppKit
import Combine
import SwiftUI

@main
enum TartarusControlMain {
    static func main() {
        if let index = CommandLine.arguments.firstIndex(of: "--window-process") {
            let arguments = CommandLine.arguments
            guard index + 1 < arguments.count, let fd = Int32(arguments[index + 1]) else {
                FileHandle.standardError.write(Data("--window-process без номера fd\n".utf8))
                exit(2)
            }
            runWindowProcess(fd: fd)
            return
        }

        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            withExtendedLifetime(delegate) {
                app.run()
            }
        }
    }

    @MainActor
    private static func runWindowProcess(fd: Int32) {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = WindowProcessDelegate(fd: fd)
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
private final class WindowProcessDelegate: NSObject, NSApplicationDelegate {
    private let model: WindowModel
    private var controller: MainWindowController?

    private var isExiting = false

    init(fd: Int32) {
        model = WindowModel(fd: fd)
        super.init()
        model.onDisconnect = { [weak self] _ in self?.exitImmediately() }
        model.onFirstSnapshot = { [weak self] in self?.showMainWindow() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppMenu.install()
        model.connect()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.commitFieldDrafts?()
        model.quit()
        return .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        exitAfterFlush()
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showMainWindow() }
        return true
    }

    private func showMainWindow() {
        guard let controller else {
            let controller = MainWindowController(model: model)
            controller.onClose = { [weak self] in self?.exitAfterFlush() }
            self.controller = controller
            controller.show()
            return
        }
        controller.show()
    }

    private func exitAfterFlush() {
        guard !isExiting else { return }
        isExiting = true
        model.commitFieldDrafts?()
        _ = model.flushAndClose()
        exit(0)
    }

    private func exitImmediately() {
        guard !isExiting else { return }
        isExiting = true
        exit(0)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let activityGuard = ActivityGuard()

    private let permissions = Permissions()
    private let launchAtLogin = LaunchAtLogin()

    private lazy var coordinator = EngineCoordinator()

    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var outsideClickMonitor: Any?
    private var cancellables: Set<AnyCancellable> = []

    private var windowLauncher: WindowProcessLauncher?

    private func makeWindowLauncher() -> WindowProcessLauncher {
        if let windowLauncher { return windowLauncher }
        let host = EngineCoordinatorWindowLinkHost(coordinator: coordinator,
                                                   permissions: permissions)
        let launcher = WindowProcessLauncher(host: host)
        windowLauncher = launcher
        return launcher
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let replaced = SingleInstance.takeOver()
        if !replaced.isEmpty {
            DiagnosticLog.write("погашено попередніх примірників: \(replaced.count)"
                                + " (\(replaced.joined(separator: ", ")))", to: .engine)
        }

        activityGuard.begin()
        launchAtLogin.enableOnFirstLaunchIfInstalled()
        AppMenu.install()
        setUpPopover()
        setUpStatusItem()

        for source in [permissions.objectWillChange, coordinator.objectWillChange] {
            source
                .receive(on: RunLoop.main)
                .sink { [weak self] in
                    self?.refreshIcon()
                    self?.startEngineIfPossible()
                    self?.coordinator.stopEngineIfPermissionLost()
                }
                .store(in: &cancellables)
        }

        startEngineIfPossible()
    }

    private func startEngineIfPossible() {
        coordinator.autoStart(permissionsGranted: permissions.allGranted)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !SingleInstance.isAnotherInstanceRunning else {
            logUnsavedOnHandover()
            return .terminateNow
        }
        guard coordinator.hasAnyUnsavedWork else { return .terminateNow }

        switch coordinator.askAboutUnsavedOnQuit() {
        case .save:
            guard coordinator.saveAllUnsaved() else {
                coordinator.reportSaveFailure()
                return .terminateCancel
            }
            return .terminateNow
        case .quit:
            return .terminateNow
        case .cancel:
            return .terminateCancel
        }
    }

    private func logUnsavedOnHandover() {
        guard coordinator.hasAnyUnsavedWork else { return }
        var names = coordinator.store.profiles
            .filter { coordinator.store.hasUnsavedChanges(id: $0.id) }
            .map(\.name)
        if let draft = coordinator.draft, coordinator.draftIsDirty,
           let name = coordinator.store.profiles.first(where: { $0.id == draft.profileId })?.name,
           !names.contains(name) {
            names.append(name)
        }
        let list = names.isEmpty ? "назви невідомі" : names.joined(separator: ", ")
        DiagnosticLog.write("передача примірнику: незбережені зміни втрачено - \(list)",
                            to: .engine)
    }

    func applicationWillTerminate(_ notification: Notification) {
        activityGuard.end()
        windowLauncher?.shutdown()
        coordinator.lighting.shutDown()
        if coordinator.state.isRunning { coordinator.stop() }
        DiagnosticLog.flush()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showWindow() }
        return true
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = item.button else { return }

        button.target = self
        button.action = #selector(handleClick)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        statusItem = item
        refreshIcon()
    }

    private func refreshIcon() {
        let state: IconState
        let name: String
        let symbol: String
        if !permissions.allGranted || coordinator.state.isFailed {
            state = .noPermission
            name = "MenuIcon-alert"
            symbol = "keyboard.badge.exclamationmark"
        } else if coordinator.state.isRunning {
            state = .running
            name = "MenuIcon-on"
            symbol = "keyboard.fill"
        } else {
            state = .idle
            name = "MenuIcon-off"
            symbol = "keyboard"
        }

        guard state != iconState || statusItem?.button?.image == nil else { return }
        iconState = state

        let image = Bundle.main.image(forResource: name)
            ?? NSImage(systemSymbolName: symbol, accessibilityDescription: "Tartarus Control")
        image?.accessibilityDescription = "Tartarus Control"
        image?.isTemplate = true
        statusItem?.button?.image = image
    }

    private enum IconState {
        case noPermission
        case running
        case idle
    }

    private var iconState: IconState?

    @objc private func handleClick() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            togglePopover()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        stopWatchingForOutsideClicks()
    }

    private func setUpPopover() {
        popover.behavior = .transient
        popover.delegate = self
        let controller = NSHostingController(
            rootView: MenuBarView(permissions: permissions,
                                  coordinator: coordinator,
                                  launchAtLogin: launchAtLogin,
                                  openWindow: { [weak self] in self?.openWindow() })
        )
        controller.sizingOptions = .preferredContentSize
        popover.contentViewController = controller
    }

    private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            watchForOutsideClicks()
        }
    }

    private func watchForOutsideClicks() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            self?.popover.performClose(nil)
        }
    }

    private func stopWatchingForOutsideClicks() {
        guard let monitor = outsideClickMonitor else { return }
        NSEvent.removeMonitor(monitor)
        outsideClickMonitor = nil
    }

    private func showMenu() {
        popover.performClose(nil)

        let menu = NSMenu()
        menu.autoenablesItems = false

        let profile = NSMenuItem(title: coordinator.activeProfileName.map { String(localized: "Profile: \($0)") }
                                 ?? String(localized: "No profile"),
                                 action: nil, keyEquivalent: "")
        profile.isEnabled = false
        menu.addItem(profile)

        menu.addItem(.separator())

        let toggle = NSMenuItem(title: coordinator.state.isRunning ? String(localized: "Stop Remapping") : String(localized: "Start Remapping"),
                                action: #selector(toggleEngine), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)

        let window = NSMenuItem(title: String(localized: "Open Window"), action: #selector(openWindow), keyEquivalent: "")
        window.target = self
        menu.addItem(window)

        let panel = NSMenuItem(title: String(localized: "Open Panel"), action: #selector(openPanel), keyEquivalent: "")
        panel.target = self
        menu.addItem(panel)

        menu.addItem(.separator())

        #if DEBUG
        let fireDebug = NSMenuItem(title: String(localized: "Fire via USB for 60 Seconds"),
                                   action: #selector(playFireDebug), keyEquivalent: "")
        fireDebug.target = self
        fireDebug.isEnabled = coordinator.state.isRunning
        menu.addItem(fireDebug)

        let tapDebug = NSMenuItem(title: String(localized: "Disable Tap for Testing"),
                                  action: #selector(disableTapDebug), keyEquivalent: "")
        tapDebug.target = self
        tapDebug.isEnabled = coordinator.state.isRunning
        menu.addItem(tapDebug)

        menu.addItem(.separator())
        #endif

        let logs = NSMenuItem(title: String(localized: "Show Logs"), action: #selector(openLogs), keyEquivalent: "")
        logs.target = self
        menu.addItem(logs)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: String(localized: "Quit"), action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func toggleEngine() {
        coordinator.toggle()
    }

    #if DEBUG
    @objc private func playFireDebug() {
        coordinator.lighting.playFireForTesting()
    }

    @objc private func disableTapDebug() {
        coordinator.scheduleTapDisableForTesting()
    }
    #endif

    @objc private func openPanel() {
        togglePopover()
    }

    @objc private func openLogs() {
        let directory = DiagnosticLog.directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(directory)
    }

    @objc private func openWindow() {
        popover.performClose(nil)
        showWindow()
    }

    private func showWindow() {
        do {
            try makeWindowLauncher().show()
        } catch {
            reportWindowLaunchFailure(error)
        }
    }

    private func reportWindowLaunchFailure(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Could not open the window")
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "OK"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
