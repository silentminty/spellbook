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
    /// To which side each year hangs: the newest in the middle, then by turns right and left.
    private static let sides: [Double] = [130, -120, 140, -130, 90, -110]

    struct FloorLine: Equatable, Sendable {
        let depth: Double
        let label: String
        let hasPhotos: Bool
    }

    /// Newest first.
    let years: [Int]
    /// How deep each of `years` hangs.
    let depths: [Double]
    /// One line for each year from the newest to the oldest. A long gap has a single line that says how long it is.
    let floor: [FloorLine]

    /// `years` is newest first, one of each.
    init(years: [Int]) {
        self.years = years
        var depths: [Double] = []
        var floor: [FloorLine] = []
        var depth = 0.0
        for (index, year) in years.enumerated() {
            depths.append(depth)
            floor.append(FloorLine(depth: depth, label: String(year), hasPhotos: true))
            guard index + 1 < years.count else { continue }
            let gap = year - years[index + 1]
            if gap > Self.longestGap {
                floor.append(
                    FloorLine(depth: depth + Double(Self.longestGap) / 2, label: "\(gap) years", hasPhotos: false))
            } else {
                for step in 1..<max(1, gap) {
                    floor.append(
                        FloorLine(depth: depth + Double(step), label: String(year - step), hasPhotos: false))
                }
            }
            depth += Double(min(gap, Self.longestGap))
        }
        self.depths = depths
        self.floor = floor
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

    /// The way the finger went: sideways or up and down, whichever is more. Positive (right or down) is back in time.
    static func travel(_ translation: CGSize) -> Double {
        Double(abs(translation.width) > abs(translation.height) ? translation.width : translation.height)
    }

    /// Where you are while the finger is down, having started at `index`.
    func position(dragging translation: CGSize, from index: Int) -> Double {
        let travel = Self.travel(translation)
        let next = clamped(index + (travel > 0 ? 1 : -1))
        let gap = next == index ? Self.give : abs(depth(next) - depth(index))
        let part = min(1, max(-1, travel / Self.dragStep))
        return depth(index) + part * gap
    }

    /// The year a swipe that started at `index` leads to: one year at most.
    func index(releasing translation: CGSize, from index: Int) -> Int {
        let travel = Self.travel(translation)
        guard abs(travel) > Self.dragThreshold else { return clamped(index) }
        return clamped(index + (travel > 0 ? 1 : -1))
    }

    /// Seconds for a walk between two positions: about 0.9 for the long ways.
    static func duration(from: Double, to: Double) -> Double { min(0.9, 0.5 + 0.1 * abs(to - from)) }

    /// The photo in front and its neighbors are sharp; the ones in the distance are thumbnails.
    static func isSharp(_ index: Int, front: Int) -> Bool { abs(index - front) <= 1 }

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

    /// Floor lines fade as they crowd together far away.
    static func floorOpacity(_ ahead: Double) -> Double {
        if ahead < 0 { return max(0, 1 + ahead / 0.6) }
        let haze = min(1, max(0.2, 1.1 - ahead * 0.07))
        return min(haze, max(0, (16 - ahead) / 4))
    }

    /// How far to the side a year hangs, in points up close.
    static func side(_ index: Int) -> Double { index <= 0 ? 0 : sides[(index - 1) % sides.count] }

    /// How far to the side you stand at a position: between two years, part of the way from one to the other.
    func side(at position: Double) -> Double {
        guard let next = depths.firstIndex(where: { $0 >= position }) else {
            return Self.side(max(0, years.count - 1))
        }
        guard next > 0 else { return Self.side(0) }
        let part = (position - depths[next - 1]) / (depths[next] - depths[next - 1])
        return Self.side(next - 1) + (Self.side(next) - Self.side(next - 1)) * part
    }
}

extension YearsCorridor {
    /// The corridor on one screen. It was drawn on a 390 × 844 point phone and scales from there; the photo in front
    /// always stays between the title and the bottom bar.
    nonisolated struct Stage: Equatable, Sendable {
        /// The whole screen.
        let size: CGSize
        /// The bottom of the title, and the top of the bottom bar.
        let top: Double
        let bottom: Double

        /// Where the corridor ends, far away.
        var horizon: Double { top - 4 }
        /// The floor under the photo in front.
        var ground: Double { bottom - min(46, max(8, size.height * 0.055)) }

        /// The photo in front.
        var photo: CGSize {
            // Sideways there is little height, so the photo takes more of it.
            let share = size.width > size.height ? 0.85 : 410.0 / 592
            let height = max(1, min(410 * size.width / 390, (ground - horizon) * share))
            return CGSize(width: height * 300 / 410, height: height)
        }

        /// How large the photo is next to the 300 point wide one of the drawing.
        var unit: Double { photo.width / 300 }

        /// The photo of a year that hangs `side` points to the side, seen from `standing` points to the side.
        func frame(side: Double, standing: Double, ahead: Double) -> CGRect {
            let scale = YearsCorridor.scale(ahead)
            let width = photo.width * scale
            let frontTop = ground - 10 * unit - photo.height
            return CGRect(
                x: size.width / 2 + (side - standing) * scale * 1.5 * unit - width / 2,
                y: horizon + (frontTop - horizon) * scale, width: width, height: photo.height * scale)
        }

        /// The photo in front, at rest.
        var front: CGRect { frame(side: 0, standing: 0, ahead: 0) }

        /// The middle of a floor line's upper edge.
        func floorPoint(standing: Double, ahead: Double) -> CGPoint {
            let scale = YearsCorridor.scale(ahead)
            return CGPoint(
                x: size.width / 2 - standing * scale * 0.4 * unit, y: horizon + (ground - horizon) * scale)
        }
    }
}
