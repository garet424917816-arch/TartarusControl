import Foundation

@MainActor
final class CoverageVisibility {
    private let visibility: WindowVisibility

    private let recheckDelays: [TimeInterval]

    private let isCovered: @MainActor () -> Bool

    private var systemVisible = false

    private var ownAppActive = false

    private var pending: [Task<Void, Never>] = []

    init(visibility: WindowVisibility,
         recheckDelays: [TimeInterval] = Timings.coverageRecheckDelays,
         isCovered: @escaping @MainActor () -> Bool) {
        self.visibility = visibility
        self.recheckDelays = recheckDelays
        self.isCovered = isCovered
    }

    func systemVisibilityChanged(_ visible: Bool) {
        systemVisible = visible
        cancelPending()
        if visible {
            evaluateVisibility()
        } else {
            visibility.update(false)
        }
    }

    func ownAppActivated() {
        ownAppActive = true
        cancelPending()
        evaluateVisibility()
    }

    func otherAppActivated() {
        ownAppActive = false
        cancelPending()
        evaluateVisibility()
        scheduleRechecks()
    }

    func windowGeometryChanged() {
        cancelPending()
        evaluateVisibility()
    }

    func windowClosed() {
        systemVisibilityChanged(false)
    }

    private func evaluateVisibility() {
        guard systemVisible else {
            visibility.update(false)
            return
        }
        guard !ownAppActive else {
            visibility.update(true)
            return
        }
        visibility.update(!isCovered())
    }

    private func scheduleRechecks() {
        for delay in recheckDelays {
            let task = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                self?.evaluateVisibility()
            }
            pending.append(task)
        }
    }

    private func cancelPending() {
        for task in pending { task.cancel() }
        pending.removeAll()
    }
}
