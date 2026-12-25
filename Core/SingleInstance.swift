import AppKit
import Foundation

enum SingleInstance {
    @discardableResult
    static func takeOver() -> [String] {
        let others = otherInstances()
        guard !others.isEmpty else { return [] }

        let paths = others.map { $0.bundleURL?.path ?? "невідомо звідки" }

        for app in others { app.terminate() }
        waitUntilGone(deadline: Date().addingTimeInterval(Timings.instanceHandover))

        let stubborn = otherInstances()
        for app in stubborn { app.forceTerminate() }
        if !stubborn.isEmpty {
            waitUntilGone(deadline: Date().addingTimeInterval(Timings.instanceHandover))
        }

        return paths
    }

    static var isAnotherInstanceRunning: Bool {
        !otherInstances().isEmpty
    }

    private static func otherInstances() -> [NSRunningApplication] {
        guard let bundleId = Bundle.main.bundleIdentifier else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
            .filter { $0.processIdentifier != me && !$0.isTerminated }
    }

    private static func waitUntilGone(deadline: Date) {
        while Date() < deadline, !otherInstances().isEmpty {
            RunLoop.current.run(until: Date().addingTimeInterval(Timings.instancePollInterval))
        }
    }
}
