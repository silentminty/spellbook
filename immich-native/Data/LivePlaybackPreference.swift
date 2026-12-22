import Foundation

/// The on-device Viewer preference for automatic Live Photo playback.
nonisolated struct LivePlaybackPreference {
    static let key = "viewer.livePlayback"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        get { defaults.object(forKey: Self.key) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.key) }
    }
}
