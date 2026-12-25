import Foundation

/// When `LibraryIndex` puts the library together again after the timeline changed: once it has been quiet for a moment,
/// so that a batch of new photos makes one rebuild, but without waiting forever for a long batch.
nonisolated enum RebuildTiming {
    static let quiet = Duration.seconds(2)
    static let longest = Duration.seconds(10)

    /// How long to wait from the latest change (`now`). `firstChange` is the first one no rebuild has taken in.
    static func delay(firstChange: Duration, now: Duration) -> Duration {
        max(.zero, min(quiet, firstChange + longest - now))
    }
}
