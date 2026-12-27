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

    /// What an equirectangular picture that isn't a whole 360° photo is called here: it is shown as a panorama.
    static let partialProjection = "PARTIAL"

    /// `asset` as this spell sees it, or nil when it can't be in the collection.
    ///
    /// Some phones mark every panorama as equirectangular, like a 360° photo. Only a picture twice as wide as tall
    /// covers the whole sphere; the others count as panoramas, down to a square, below which nobody turned around.
    static func candidate(_ asset: Asset) -> Asset? {
        guard asset.isImage, !asset.isTrashed else { return nil }
        guard asset.isPhotoSphere else { return asset.ratio >= minimumRatio ? asset : nil }
        if abs(asset.ratio - 2) < 0.05 { return asset }
        guard asset.ratio >= 1 else { return nil }
        var panorama = asset
        panorama.projectionType = partialProjection
        return panorama
    }

    /// Every photo that could count, newest first. `favorites` are hearts given or taken away in the app.
    static func candidates(in assets: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:]) -> [Asset] {
        gather(assets, removed: removed, favorites: favorites, by: candidate)
    }

    /// Pictures with the exact shape of a 360° photo that aren't marked as one: exporting can strip the mark.
    /// Whether they are is up to their pixels (`wraps`). They come out marked.
    static func unmarked(in assets: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:]) -> [Asset] {
        gather(assets, removed: removed, favorites: favorites) { asset in
            guard asset.isImage, !asset.isTrashed, asset.projectionType?.isEmpty != false, abs(asset.ratio - 2) < 0.002
            else { return nil }
            var sphere = asset
            sphere.projectionType = "EQUIRECTANGULAR"
            return sphere
        }
    }

    private static func gather(
        _ assets: [Asset], removed: Set<String>, favorites: [String: Bool],
        by pick: (Asset) -> Asset?
    ) -> [Asset] {
        var found: [Asset] = []
        for asset in assets {
            guard var picked = pick(asset), !removed.contains(asset.id) else { continue }
            if let favorite = favorites[asset.id] { picked.isFavorite = favorite }
            found.append(picked)
        }
        return found.sorted(by: ByHeart.newestFirst)
    }

    /// The candidates that count, in the same order. One marked by the camera always does; another panorama only when
    /// it kept its camera details, which leaves out banners and cropped screenshots. `cameraIDs` is nil while unknown.
    static func places(_ candidates: [Asset], cameraIDs: Set<String>?) -> [Asset] {
        candidates.filter { isMarked($0) || cameraIDs?.contains($0.id) == true }
    }

    private static func isMarked(_ asset: Asset) -> Bool {
        asset.isPhotoSphere || asset.projectionType == partialProjection
    }

    /// Whether the camera list is needed to tell which of the candidates count.
    static func needsCameraList(_ candidates: [Asset]) -> Bool {
        candidates.contains { !isMarked($0) }
    }

    /// Where the page goes when the photo it shows, `id`, is deleted: the next one in the old order, or the one
    /// before it when it was the last.
    static func place(after id: String, in old: [Asset], remaining: [Asset]) -> Asset? {
        guard let index = old.firstIndex(where: { $0.id == id }) else { return remaining.first }
        let byID = Dictionary(remaining.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return old[(index + 1)...].lazy.compactMap { byID[$0.id] }.first
            ?? old[..<index].reversed().lazy.compactMap { byID[$0.id] }.first
    }

    /// The place `step` further along than `id` in `places`, or nil past either end.
    static func neighbor(of id: String, by step: Int, in places: [Asset]) -> Asset? {
        guard let index = places.firstIndex(where: { $0.id == id }), places.indices.contains(index + step) else {
            return nil
        }
        return places[index + step]
    }

    static func countLine(_ visits: [WideWorldVisit]) -> String {
        let photos = visits.reduce(0) { $0 + $1.photos.count }
        let first = photos == 1 ? "1 photo" : "\(photos) photos"
        return first + (visits.count == 1 ? " from 1 visit" : " from \(visits.count) visits")
    }

    /// Whether a small copy of a 2:1 picture (RGBA, 8 bits each) wraps around: its left and right edges meet, and its
    /// top and bottom rows, which are the points straight up and down, are each one color.
    static func wraps(rgba: [UInt8], width: Int, height: Int) -> Bool {
        guard width > 1, height > 1, rgba.count >= width * height * 4 else { return false }
        func distance(_ x: Int, _ y: Int, _ color: (Int) -> Double) -> Double {
            let i = (y * width + x) * 4
            return (0..<3).reduce(0) { $0 + abs(Double(rgba[i + $1]) / 255 - color($1)) } / 3
        }
        func spread(_ y: Int) -> Double {
            let mean = (0..<3).map { c in
                (0..<width).reduce(0) { $0 + Double(rgba[(y * width + $1) * 4 + c]) / 255 } / Double(width)
            }
            return (0..<width).reduce(0) { $0 + distance($1, y) { mean[$0] } } / Double(width)
        }
        let seam =
            (0..<height).reduce(0.0) { sum, y in
                sum + distance(0, y) { Double(rgba[(y * width + width - 1) * 4 + $0]) / 255 }
            } / Double(height)
        return seam < 0.04 && spread(0) < 0.05 && spread(height - 1) < 0.05
    }

    /// The words for a place: where it is, when it is known, or else nil.
    static func placeName(_ asset: Asset) -> String? {
        [asset.city, asset.country].compactMap { $0 }.first { !$0.isEmpty }
    }

    /// What VoiceOver reads for a photo: "Panorama, Grand Canyon, October 2019, 3 of 14".
    static func label(for asset: Asset, place: String? = nil, monthYear: String, index: Int?, count: Int) -> String {
        [
            asset.isPhotoSphere ? "360° photo" : "Panorama", place ?? placeName(asset), monthYear,
            index.map { "\($0 + 1) of \(count)" },
        ].compactMap { $0 }.joined(separator: ", ")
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
