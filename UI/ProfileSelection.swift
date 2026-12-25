import Foundation

@MainActor
final class ProfileSelection: ObservableObject {
    @Published var selectedId: UUID?

    @Published private(set) var renameRequests = 0

    func requestRename() {
        renameRequests += 1
    }

    @Published private(set) var commitRequests = 0

    func requestCommit() {
        commitRequests += 1
    }
}
