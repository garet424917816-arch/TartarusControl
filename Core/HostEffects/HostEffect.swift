import Foundation

protocol HostEffect: Sendable {
    mutating func nextFrame(at time: TimeInterval) -> Frame

    var isSettled: Bool { get }
}

extension HostEffect {
    var isSettled: Bool { false }
}
