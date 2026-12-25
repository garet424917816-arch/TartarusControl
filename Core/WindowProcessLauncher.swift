import AppKit
import Foundation

enum WindowLaunchError: LocalizedError {
    case helperMissing(String)
    case socketpair(Int32)
    case spawnSetup
    case spawn(Int32)

    var errorDescription: String? {
        switch self {
        case .helperMissing(let path):
            return String(localized: "The window helper is missing: \(path)")
        case .socketpair(let code):
            return String(localized: "Could not create the window channel: \(String(cString: strerror(code)))")
        case .spawnSetup:
            return String(localized: "Could not prepare the window process.")
        case .spawn(let code):
            return String(localized: "Could not start the window process: \(String(cString: strerror(code)))")
        }
    }
}

@MainActor
final class WindowProcessLauncher {
    static let helperRelativePath =
        "Contents/Helpers/Tartarus Control.app/Contents/MacOS/TartarusControl"

    private static let childSocketFD: Int32 = 9

    private let host: WindowLinkHost
    private let outboxLimit: Int

    private var link: WindowLink?
    private var pid: pid_t?
    private var reaper: DispatchSourceProcess?

    init(host: WindowLinkHost, outboxLimit: Int = Timings.windowOutboxLimit) {
        self.host = host
        self.outboxLimit = outboxLimit
    }

    func show() throws {
        if let link, let pid {
            link.sendActivate()
            activateWhenReady(pid: pid, attemptsLeft: Self.pollAttempts)
            return
        }
        tearDownStale()

        let spawned = try spawn()
        let link = WindowLink(fd: spawned.fd, host: host, outboxLimit: outboxLimit)
        link.onDisconnect = { [weak self] reason in
            self?.handleDisconnect(reason)
        }
        self.link = link
        self.pid = spawned.pid
        reaper = makeWindowReapSource(pid: spawned.pid) { [weak self] in
            self?.childExited(spawned.pid)
        }

        link.start()
        log("вікно: запущено pid \(spawned.pid)")
        activateWhenReady(pid: spawned.pid, attemptsLeft: Self.pollAttempts)
    }

    func shutdown() {
        link?.shutDown()
        link = nil
        reaper?.cancel()
        reaper = nil
        pid = nil
    }

    private var helperExecutableURL: URL {
        Bundle.main.bundleURL.appendingPathComponent(Self.helperRelativePath)
    }

    private func spawn() throws -> (pid: pid_t, fd: Int32) {
        let executable = helperExecutableURL
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            let error = WindowLaunchError.helperMissing(executable.path)
            log("вікно: \(error.localizedDescription)")
            throw error
        }

        var sockets: [Int32] = [0, 0]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets) == 0 else {
            let error = WindowLaunchError.socketpair(errno)
            log("вікно: \(error.localizedDescription)")
            throw error
        }
        let parentFD = sockets[0]
        let childFD = sockets[1]

        var fileActions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        guard posix_spawn_file_actions_init(&fileActions) == 0,
              posix_spawnattr_init(&attributes) == 0 else {
            close(parentFD)
            close(childFD)
            let error = WindowLaunchError.spawnSetup
            log("вікно: \(error.localizedDescription)")
            throw error
        }
        defer {
            posix_spawn_file_actions_destroy(&fileActions)
            posix_spawnattr_destroy(&attributes)
        }

        _ = posix_spawn_file_actions_addopen(&fileActions, 0, "/dev/null", O_RDONLY, 0)
        _ = posix_spawn_file_actions_addopen(&fileActions, 1, "/dev/null", O_WRONLY, 0)
        _ = posix_spawn_file_actions_adddup2(&fileActions, 2, 2)
        _ = posix_spawn_file_actions_adddup2(&fileActions, childFD,
                                             Self.childSocketFD)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))

        var argv: [UnsafeMutablePointer<CChar>?] = [
            strdup(executable.path),
            strdup("--window-process"),
            strdup(String(Self.childSocketFD)),
            nil,
        ]
        defer {
            for pointer in argv where pointer != nil {
                free(pointer)
            }
        }

        var childPID: pid_t = 0
        let result = executable.path.withCString { path in
            posix_spawn(&childPID, path, &fileActions, &attributes, &argv, environ)
        }
        close(childFD)
        guard result == 0 else {
            close(parentFD)
            let error = WindowLaunchError.spawn(result)
            log("вікно: \(error.localizedDescription)")
            throw error
        }
        return (pid: childPID, fd: parentFD)
    }

    private static var pollAttempts: Int {
        Int(Timings.windowProcessPollTimeout / Timings.windowProcessPollInterval)
    }

    private func activateWhenReady(pid: pid_t, attemptsLeft: Int) {
        guard self.pid == pid else { return }
        if let application = NSRunningApplication(processIdentifier: pid) {
            let activated = application.activate(from: .current, options: [])
            if !activated {
                log("вікно: activate(from:) відмовив для pid \(pid)")
            }
            return
        }
        guard attemptsLeft > 0 else {
            log("вікно: процес \(pid) не зʼявився в NSRunningApplication")
            return
        }
        windowScheduleOnMain(after: Timings.windowProcessPollInterval) { [weak self] in
            self?.activateWhenReady(pid: pid, attemptsLeft: attemptsLeft - 1)
        }
    }

    private func handleDisconnect(_ reason: WindowDisconnectReason) {
        link = nil
        if reason == .outboxOverflow, let pid {
            kill(pid, SIGKILL)
        }
    }

    private func childExited(_ exited: pid_t) {
        guard pid == exited else { return }
        reaper?.cancel()
        reaper = nil
        pid = nil
    }

    private func tearDownStale() {
        if let link {
            link.onDisconnect = nil
            link.close()
            self.link = nil
        }
        if let pid {
            kill(pid, SIGKILL)
            reaper?.cancel()
            reaper = nil
            reapWindowProcessInBackground(pid: pid)
            self.pid = nil
        }
        reaper?.cancel()
        reaper = nil
    }

    private func log(_ message: String) {
        DiagnosticLog.write(message, to: .engine)
    }
}

nonisolated func reapWindowProcessInBackground(pid: pid_t) {
    DispatchQueue.global(qos: .utility).async {
        var status: Int32 = 0
        _ = waitpid(pid, &status, 0)
    }
}

nonisolated func makeWindowReapSource(
    pid: pid_t,
    onExit: @escaping @MainActor @Sendable () -> Void
) -> DispatchSourceProcess {
    let queue = DispatchQueue(label: "photo.redkov.TartarusControl.window-reap-\(pid)")
    let source = DispatchSource.makeProcessSource(identifier: pid,
                                                  eventMask: .exit,
                                                  queue: queue)
    source.setEventHandler {
        var status: Int32 = 0
        _ = waitpid(pid, &status, WNOHANG)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                onExit()
            }
        }
    }
    source.resume()
    return source
}
