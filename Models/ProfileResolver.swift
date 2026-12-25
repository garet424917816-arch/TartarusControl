import Foundation

struct ProfileResolver {
    var profiles: [Profile]

    var manualChoiceId: UUID?

    var clickedProfileId: UUID?

    var autoSwitchEnabled: Bool

    var frontmostBundleId: String?
    var frontmostBundlePath: String?

    var frontmostWindowTitle: String? = nil

    var windowProfileId: UUID? = nil

    func resolve() -> Profile? {
        if let windowed = profile(windowProfileId) { return windowed }

        guard autoSwitchEnabled else { return manualChoice ?? defaultProfile }

        if let clicked = profile(clickedProfileId) { return clicked }
        return boundProfile ?? fallbackProfile
    }

    var boundProfile: Profile? {
        if let title = frontmostWindowTitle,
           let byWindow = windowBoundProfile(frontmostWindowTitle: title) {
            return byWindow
        }

        if let path = frontmostBundlePath,
           let exact = profiles.first(where: {
               $0.appBundlePath == path && $0.windowTitleRule == nil
           }) {
            return exact
        }
        if let bundleId = frontmostBundleId,
           let byId = profiles.first(where: {
               $0.appBundlePath == nil && $0.appBinding == bundleId
                   && $0.windowTitleRule == nil
           }) {
            return byId
        }
        return nil
    }

    func windowBoundProfile(frontmostWindowTitle title: String) -> Profile? {
        var best: (profile: Profile, pathMatch: Bool, prefixLength: Int)?

        for profile in profiles {
            guard let prefix = profile.windowTitleRule, title.hasPrefix(prefix) else {
                continue
            }

            let pathMatch: Bool
            if let profilePath = profile.appBundlePath {
                guard frontmostBundlePath == profilePath else { continue }
                pathMatch = true
            } else if let identifier = profile.appBinding {
                guard frontmostBundleId == identifier else { continue }
                pathMatch = false
            } else {
                continue
            }

            guard let current = best else {
                best = (profile, pathMatch, prefix.count)
                continue
            }
            if pathMatch != current.pathMatch {
                if pathMatch { best = (profile, pathMatch, prefix.count) }
            } else if prefix.count > current.prefixLength {
                best = (profile, pathMatch, prefix.count)
            }
        }
        return best?.profile
    }

    private var fallbackProfile: Profile? {
        if let chosen = manualChoice, !chosen.isAppBound { return chosen }
        return defaultProfile
    }

    private var manualChoice: Profile? { profile(manualChoiceId) }

    private var defaultProfile: Profile? {
        profiles.first(where: \.isDefault) ?? profiles.first
    }

    private func profile(_ id: UUID?) -> Profile? {
        guard let id else { return nil }
        return profiles.first { $0.id == id }
    }
}

