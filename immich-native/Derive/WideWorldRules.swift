import Foundation

/// Rules for the Wide world spell: which photos are wide enough to stand inside, their order, which one today
/// shows, and how far around each goes. Everything here is pure; the day and the random generator are passed in.
nonisolated enum WideWorldRules {
    /// A panorama is at least this many times as wide as it is tall.
    static let minimumRatio = 2.3
    /// How far a panorama goes around, in radians, for each unit of its ratio. A phone panorama covers about
    /// 1 radian from top to bottom, so turning your body matches the photo.
    static let radiansPerRatio = 1.0
    static let maximumSweep = 5.2
    static let unavailable = SpellAvailability.unavailable("Needs a panorama or 360° photo")

    static func sweep(ratio: Double, isSphere: Bool) -> Double {
        isSphere ? 2 * .pi : min(ratio * radiansPerRatio, maximumSweep)
    }

    /// Whether `asset` could be in the collection: a 360° photo, or a wide picture still waiting for the camera list.
    static func isCandidate(_ asset: Asset) -> Bool {
        asset.isImage && !asset.isTrashed && (asset.isPhotoSphere || asset.ratio >= minimumRatio)
    }

    /// Every photo that could count, newest first. `favorites` are hearts given or taken away in the app.
    static func candidates(in assets: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:]) -> [Asset] {
        var found: [Asset] = []
        for var asset in assets where isCandidate(asset) && !removed.contains(asset.id) {
            if let favorite = favorites[asset.id] { asset.isFavorite = favorite }
            found.append(asset)
        }
        return found.sorted(by: ByHeart.newestFirst)
    }

    /// The candidates that count, in the same order. A 360° photo always does; a panorama only when it kept its
    /// camera details, which leaves out banners and cropped screenshots. `cameraIDs` is nil while unknown.
    static func places(_ candidates: [Asset], cameraIDs: Set<String>?) -> [Asset] {
        candidates.filter { $0.isPhotoSphere || cameraIDs?.contains($0.id) == true }
    }

    /// Whether the camera list is needed to tell which of the candidates count.
    static func needsCameraList(_ candidates: [Asset]) -> Bool {
        candidates.contains { !$0.isPhotoSphere }
    }

    /// The place a day settled on.
    struct Pick: Codable, Equatable, Sendable {
        let day: Int
        let id: String
    }

    /// Today's place, or nil when there is none to show.
    ///
    /// A new photo (one `known` doesn't have) goes first; `places` run newest first, so it is the one taken last.
    /// Otherwise the day keeps its pick. A new day, or a pick that is gone, draws at random from the places never
    /// shown, then takes the one shown longest ago, so none repeats until all have had a day.
    ///
    /// - Parameters:
    ///   - known: The collection as the app last knew it; nil before the first look, when nothing counts as new.
    ///   - shown: Ids of earlier days' places, from the longest ago to the latest.
    ///   - canDraw: False while the collection may be missing photos. Nothing is drawn then: the last pick stays
    ///     while it is there.
    static func place(
        in places: [Asset], known: Set<String>?, shown: [String], pick: Pick?, day: Int, canDraw: Bool,
        using rng: inout some RandomNumberGenerator
    ) -> Asset? {
        if let known, let new = places.first(where: { !known.contains($0.id) }) { return new }
        let kept = pick.flatMap { pick in places.first { $0.id == pick.id } }
        if let kept, pick?.day == day || !canDraw { return kept }
        guard canDraw else { return nil }
        let seen = Set(shown)
        if let unseen = places.filter({ !seen.contains($0.id) }).randomElement(using: &rng) { return unseen }
        let byID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return shown.lazy.compactMap { byID[$0] }.first
    }
}
