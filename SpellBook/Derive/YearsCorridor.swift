import CoreGraphics
import Foundation

/// The corridor of Years ago today: one photo per year hanging in the dark, farther away the longer ago it was. A
/// position is a depth in years behind the newest one, and `ahead` is how many years behind that position something is
/// (negative once you have walked past it). Everything here is pure.
nonisolated struct YearsCorridor: Equatable, Sendable {
    /// A gap of more than this many years counts as this many.
    static let longestGap = 5
    /// How far the finger goes for one swipe, in points.
    static let dragStep = 240.0
    /// Let go farther than this and the walk goes on, otherwise it returns.
    static let dragThreshold = 45.0
    /// How far a drag past either end gives, in years.
    private static let give = 0.4
    /// How far to the left the corridor runs, all the way at its end, in points up close.
    static let drift = 300.0

    /// Newest first.
    let years: [Int]
    /// How deep each of `years` hangs.
    let depths: [Double]

    /// `years` is newest first, one of each.
    init(years: [Int]) {
        self.years = years
        var depths: [Double] = []
        var depth = 0.0
        for (index, year) in years.enumerated() {
            depths.append(depth)
            guard index + 1 < years.count else { continue }
            let gap = year - years[index + 1]
            depth += Double(min(gap, Self.longestGap))
        }
        self.depths = depths
    }

    /// The year asked for, or the closest one there is; the newest without one.
    func index(nearest year: Int?) -> Int {
        guard let year else { return 0 }
        return years.indices.min { abs(years[$0] - year) < abs(years[$1] - year) } ?? 0
    }

    /// One of the years, however far `index` points.
    func clamped(_ index: Int) -> Int { min(max(0, index), max(0, years.count - 1)) }

    func depth(_ index: Int) -> Double { depths.isEmpty ? 0 : depths[clamped(index)] }

    // MARK: Moving

    /// Whether a finger goes sideways or up and down, whichever is more.
    static func isSideways(_ translation: CGSize) -> Bool { abs(translation.width) > abs(translation.height) }

    /// How far the finger went along its way. Positive (right or down) is back in time.
    static func travel(_ translation: CGSize, isSideways: Bool) -> Double {
        Double(isSideways ? translation.width : translation.height)
    }

    /// Where you are while the finger is down, `travel` points from where it started at `index`.
    func position(dragging travel: Double, from index: Int) -> Double {
        let next = clamped(index + (travel > 0 ? 1 : -1))
        let gap = next == index ? Self.give : abs(depth(next) - depth(index))
        let part = min(1, max(-1, travel / Self.dragStep))
        return depth(index) + part * gap
    }

    /// The year a swipe that started at `index` leads to: one year at most.
    func index(releasing travel: Double, from index: Int) -> Int {
        guard abs(travel) > Self.dragThreshold else { return clamped(index) }
        return clamped(index + (travel > 0 ? 1 : -1))
    }

    /// The length of the spring for a walk between two positions. It comes to rest about half as long again later: 0.9
    /// seconds for the long ways.
    static func duration(from: Double, to: Double) -> Double { min(0.6, 0.4 + 0.05 * abs(to - from)) }

    /// The photo in front and its neighbors are sharp; the ones in the distance are thumbnails. On a large screen the
    /// distance is large too, and `reach` more years are sharp.
    static func isSharp(_ index: Int, front: Int, reach: Int = 1) -> Bool { abs(index - front) <= reach }

    /// The years whose people are asked for: the front one and the two behind it.
    func peopleYears(front: Int) -> [Int] {
        years.indices.filter { $0 >= front && $0 <= front + 2 }.map { years[$0] }
    }

    // MARK: Perspective

    /// How large something `ahead` years away is.
    static func scale(_ ahead: Double) -> Double { 1 / (1 + 0.15 * max(ahead, -3)) }

    /// A photo you walk past is gone within 0.9 of a year.
    static func opacity(_ ahead: Double) -> Double { ahead < 0 ? max(0, 1 + ahead / 0.9) : 1 }

    /// How much the dark covers a photo in the distance.
    static func darkness(_ ahead: Double) -> Double { min(0.55, max(0, ahead * 0.06)) }

    /// The words on a photo belong to the one in front.
    static func captionOpacity(_ ahead: Double) -> Double { max(0, 1 - abs(ahead) / 0.8) }
}

extension YearsCorridor {
    /// The photo that stands for a year. `photo` is the one the page was opened from, which keeps its place. `shown`
    /// is the one you are looking at, which isn't swapped. `tile` is the one that came from the Home tile. Without
    /// them, or when they are gone, it is the year's cover.
    static func cover(
        of assets: [Asset], photo: String?, shown: String?, tile: String?, people: [String: [PersonDTO]]?
    ) -> Asset? {
        for id in [photo, shown, tile] {
            if let id, let asset = assets.first(where: { $0.id == id }) { return asset }
        }
        return Spells.yearsAgoTodayCover(assets, peopleByAssetID: people)
    }

    /// How a window hangs its corridor.
    nonisolated enum Room: Equatable, Sendable {
        /// iPhone, and a narrow window on iPad.
        case narrow
        /// iPad upright: the front photo is a little to the right.
        case tall
        /// iPad sideways: the front photo is on the right, and the older years fill the left.
        case wide

        init(window: CGSize, isPad: Bool) {
            if !isPad || window.width < 700 || window.height < 500 {
                self = .narrow
            } else {
                self = window.width > window.height && window.width >= 800 ? .wide : .tall
            }
        }
    }

    /// The corridor on one screen. It was drawn on a 390 × 844 point phone and scales from there; the photo in front
    /// always stays between the title and the bottom bar, except in a wide room, where it hangs beside the title.
    nonisolated struct Stage: Equatable, Sendable {
        /// The whole screen.
        let size: CGSize
        /// The bottom of the title, and the top of the bottom bar.
        let top: Double
        let bottom: Double
        var room = Room.narrow
        /// Where the window's safe area starts.
        var safeTop = 0.0

        /// Where the corridor ends, far away.
        var horizon: Double {
            switch room {
            case .narrow: top - 4
            case .tall: top + 24
            // Level with the middle of the photo in front.
            case .wide: frontBottom - photo.height * 0.486
            }
        }

        /// The middle of the photo in front.
        private var middle: Double {
            switch room {
            case .narrow: size.width / 2
            case .tall: size.width * 0.598
            case .wide: size.width * 0.678
            }
        }

        /// How far to the left the corridor runs, all the way at its end.
        private var drift: Double {
            switch room {
            case .narrow: YearsCorridor.drift * unit
            case .tall: size.width * 0.683
            case .wide: size.width * 0.8415
            }
        }

        private var frontBottom: Double {
            switch room {
            case .narrow: ground - 10 * unit
            case .tall: bottom - 50
            case .wide: bottom - 42
            }
        }

        /// Just under the photo in front.
        var ground: Double { bottom - min(46, max(8, size.height * 0.055)) }

        /// The photo in front.
        var photo: CGSize {
            let height: Double
            switch room {
            case .narrow:
                // Sideways there is little height, so the photo takes more of it.
                let share = size.width > size.height ? 0.85 : 410.0 / 592
                height = max(1, min(410 * size.width / 390, (ground - horizon) * share))
            case .tall:
                height = max(1, min(size.width * 0.66 * 410 / 300, (frontBottom - horizon) * 0.826))
            case .wide:
                height = max(1, min(size.width * 0.4 * 410 / 300, frontBottom - safeTop - 40))
            }
            return CGSize(width: height * 300 / 410, height: height)
        }

        /// How large the photo is next to the 300 point wide one of the drawing.
        var unit: Double { photo.width / 300 }

        /// The photo of a year. They all recede toward one point, up and to the left, so walking is one steady motion.
        func frame(ahead: Double) -> CGRect {
            let scale = YearsCorridor.scale(ahead)
            let width = photo.width * scale
            let frontTop = frontBottom - photo.height
            return CGRect(
                x: middle - drift * (1 - scale) - width / 2,
                y: horizon + (frontTop - horizon) * scale, width: width, height: photo.height * scale)
        }

        /// The photo in front, at rest.
        var front: CGRect { frame(ahead: 0) }
    }
}
