import Foundation

struct ProfileChoice: Equatable {
    private(set) var clickedProfileId: UUID?

    private(set) var titleProfileId: UUID?

    enum Persistence: Equatable {
        case saved
        case untilFocusChange
    }

    mutating func click(_ profile: Profile, autoSwitchEnabled: Bool) -> Persistence {
        clickedProfileId = profile.id
        return profile.isAppBound && autoSwitchEnabled ? .untilFocusChange : .saved
    }

    mutating func focusChanged() {
        clickedProfileId = nil
    }

    mutating func contextChanged(appActivated: Bool, titleProfileId: UUID?) {
        if appActivated || titleProfileId != self.titleProfileId {
            clickedProfileId = nil
        }
        self.titleProfileId = titleProfileId
    }

    func resolver(profiles: [Profile],
                  manualChoiceId: UUID?,
                  autoSwitchEnabled: Bool,
                  frontmostBundleId: String?,
                  frontmostBundlePath: String?,
                  windowProfileId: UUID? = nil,
                  frontmostWindowTitle: String? = nil) -> ProfileResolver {
        ProfileResolver(profiles: profiles,
                        manualChoiceId: manualChoiceId,
                        clickedProfileId: clickedProfileId,
                        autoSwitchEnabled: autoSwitchEnabled,
                        frontmostBundleId: frontmostBundleId,
                        frontmostBundlePath: frontmostBundlePath,
                        frontmostWindowTitle: frontmostWindowTitle,
                        windowProfileId: windowProfileId)
    }
}
