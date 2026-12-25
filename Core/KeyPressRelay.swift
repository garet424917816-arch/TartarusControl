import Foundation
import Synchronization

final class KeyPressRelay: Sendable {
    private struct State {
        var pending: [String] = []
        var wake: (@Sendable () -> Void)?
        var asleep = false
    }

    private let state = Mutex(State())

    init() {}

    func press(_ keyName: String) {
        let wake: (@Sendable () -> Void)? = state.withLock { state in
            guard state.wake != nil else { return nil }
            state.pending.append(keyName)
            guard state.asleep else { return nil }
            state.asleep = false
            return state.wake
        }
        wake?()
    }

    func attach(wake: @escaping @Sendable () -> Void) {
        state.withLock { state in
            state.pending.removeAll()
            state.asleep = false
            state.wake = wake
        }
    }

    func detach() {
        state.withLock { state in
            state.wake = nil
            state.pending.removeAll()
            state.asleep = false
        }
    }

    func drain() -> [String] {
        state.withLock { state in
            guard !state.pending.isEmpty else { return [] }
            let keys = state.pending
            state.pending.removeAll(keepingCapacity: true)
            return keys
        }
    }

    func markAsleepIfIdle() -> Bool {
        state.withLock { state in
            guard state.wake != nil, state.pending.isEmpty else { return false }
            state.asleep = true
            return true
        }
    }
}
