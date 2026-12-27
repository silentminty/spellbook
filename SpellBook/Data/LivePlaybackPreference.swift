import Foundation

/// The on-device Viewer preference for automatic Live Photo playback.
nonisolated struct LivePlaybackPreference {
    static let key = "viewer.livePlayback"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Whether landing on a Live Photo plays its motion once, muted: the setting is on and Reduce Motion is off.
    /// Touch and hold plays either way.
    static func shouldAutoPlay(enabled: Bool, reduceMotion: Bool, isLivePhoto: Bool) -> Bool {
        enabled && !reduceMotion && isLivePhoto
    }

    var isEnabled: Bool {
        get { defaults.object(forKey: Self.key) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.key) }
    }
}
