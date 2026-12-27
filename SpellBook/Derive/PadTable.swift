import Foundation
import CoreGraphics

/// A stationary table in window points. Saved distances use the axes of the corresponding mockup.
nonisolated struct PadTable: Equatable, Sendable {
    let size: CGSize
    let safe: CGRect
    let board: TableMovesStore.Board
    let stretch: CGSize
    /// Screen points per design point, the same for both dimensions of every drawing.
    let scale: CGFloat

    init(size: CGSize, safe: CGRect) {
        self.size = size
        self.safe = safe
        board = size.width >= size.height ? .wide : .tall
        stretch = CGSize(
            width: size.width / (board == .wide ? 1180 : 820), height: size.height / (board == .wide ? 820 : 1180))
        scale = max(0, min(1.3, stretch.width, stretch.height))
    }

    /// The objects keep their own places even while neighbors are missing.
    nonisolated private struct Spot: Sendable {
        let object: TableObject
        let size: CGSize
        let tilt: Double
        let wide: CGPoint
        let tall: CGPoint

        init(
            _ object: TableObject, _ width: CGFloat, _ height: CGFloat, _ tilt: Double,
            _ x: CGFloat, _ y: CGFloat, _ tallX: CGFloat, _ tallY: CGFloat
        ) {
            self.object = object
            size = CGSize(width: width, height: height)
            self.tilt = tilt
            wide = CGPoint(x: x, y: y)
            tall = CGPoint(x: tallX, y: tallY)
        }
    }

    private static let spots = [
        Spot(.today, 300, 330, 0, 590, 358, 410, 398),
        Spot(.spell(.yearsAgoToday), 118, 136, 5, 118, 228, 105, 262),
        Spot(.spell(.silver), 140, 175, -7, 300, 306, 118, 520),
        Spot(.spell(.colorOfYear), 250, 150, 4, 420, 116, 500, 122),
        Spot(.spell(.passport), 200, 231, 3, 838, 196, 690, 300),
        Spot(.spell(.impossibleDay), 160, 203, -5, 1050, 262, 700, 560),
        Spot(.spell(.peopleOverTime), 82, 296, -8, 108, 480, 92, 812),
        Spot(.spell(.livePortraits), 140, 182, -5, 306, 516, 292, 712),
        Spot(.spell(.spin), 200, 152, 4, 1010, 528, 672, 806),
        Spot(.spell(.lastTrip), 300, 190, -3, 560, 650, 340, 936),
        Spot(.allPhotos, 178, 148, -4, 286, 684, 168, 1078),
        Spot(.spell(.wideWorld), 176, 167, -3, 850, 676, 612, 1074),
    ]

    /// The title stops short of Palette even when the user has since moved it.
    var titleWidth: CGFloat {
        let palette = Self.spots.first { $0.object == .spell(.colorOfYear) }
        let left = board == .wide ? palette?.wide.x : palette?.tall.x
        guard let palette, let left else { return 0 }
        return left * stretch.width - Self.footprint(palette.size, tilt: palette.tilt).width * scale / 2
    }

    func layout(_ objects: Set<TableObject>, moves: TableMoves) -> SpellTable.Layout {
        let places = Self.spots.compactMap { spot -> SpellTable.Place? in
            guard objects.contains(spot.object) else { return nil }
            let design = board == .wide ? spot.wide : spot.tall
            let home = CGPoint(x: design.x * stretch.width, y: design.y * stretch.height)
            let size = CGSize(width: spot.size.width * scale, height: spot.size.height * scale)
            let center = moves.offset(of: spot.object).map { offset in
                SpellTable.clamp(
                    CGPoint(x: home.x + offset.width * stretch.width, y: home.y + offset.height * stretch.height),
                    size: Self.footprint(size, tilt: spot.tilt), in: safe)
            }
            return SpellTable.Place(
                object: spot.object, center: center ?? home, size: size, tilt: spot.tilt,
                home: home, rank: moves.rank(of: spot.object))
        }.sorted { ($0.center.y, $0.center.x) < ($1.center.y, $1.center.x) }
        return SpellTable.Layout(
            places: places, scale: scale, bounds: safe, nameRoom: SpellTable.nameRoom, moveScale: stretch)
    }

    /// Leave room for the corners and the largest lit size, including at the end of a drag.
    static func footprint(_ size: CGSize, tilt: Double) -> CGSize {
        let radians = tilt * .pi / 180
        let x = abs(cos(radians)), y = abs(sin(radians))
        return CGSize(
            width: max(44, (size.width * x + size.height * y) * 1.05),
            height: max(44, (size.height * x + size.width * y) * 1.05))
    }

    func nameY(_ place: SpellTable.Place, height: CGFloat, gap: CGFloat) -> CGFloat {
        let reach = Self.footprint(place.size, tilt: place.tilt).height / 2 + gap + height / 2
        let below = place.center.y + reach
        return below + height / 2 <= safe.maxY ? below : max(safe.minY + height / 2, place.center.y - reach)
    }

    /// The same direction test as the horizontal pan on the pile.
    static func pileSwipe(_ delta: CGSize) -> Bool { abs(delta.width) > abs(delta.height) }

    /// The lamp's distance to the nearest point of the tilted rectangle.
    static func distance(_ point: CGPoint, to place: SpellTable.Place) -> CGFloat {
        let angle = place.tilt * .pi / 180
        let dx = point.x - place.center.x, dy = point.y - place.center.y
        let x = abs(dx * cos(angle) + dy * sin(angle)) - place.size.width / 2
        let y = abs(dy * cos(angle) - dx * sin(angle)) - place.size.height / 2
        return hypot(max(0, x), max(0, y))
    }

    static func light(_ point: CGPoint, on place: SpellTable.Place, scale: CGFloat) -> Double {
        let part = max(0, 1 - hypot(point.x - place.center.x, point.y - place.center.y) / max(1, 520 * scale))
        return part * part * (3 - 2 * part)
    }
}

nonisolated extension SpellTable.Layout {
    /// At rest even a distant object can win. Under a finger, allow bare table and keep the light
    /// through a small hesitation at a boundary. Overlapping objects follow their stacking order.
    func nearest(to point: CGPoint, keeping current: TableObject? = nil, resting: Bool = false) -> TableObject? {
        // Prefer a center only at an exact tie of edges. A moved object keeps its rank in a pile.
        let distances = places.map { PadTable.distance(point, to: $0) }
        guard
            let best = places.indices.min(by: { a, b in
                if distances[a] == 0, distances[b] == 0, places[a].center != places[b].center {
                    if places[a].center == point { return true }
                    if places[b].center == point { return false }
                }
                if distances[a] != distances[b] { return distances[a] < distances[b] }
                return (places[a].rank ?? -1, a) > (places[b].rank ?? -1, b)
            }), resting || distances[best] <= 96 * scale
        else { return nil }
        if !resting, places[best].center != point, let old = places.firstIndex(where: { $0.object == current }),
            distances[old] <= distances[best] + 12 * scale
        {
            return current
        }
        return places[best].object
    }
}
