import Foundation
import CoreGraphics

// Rules for Home's Table layout: where each object lies, and which photos the box of prints holds.
// Everything here is pure. Spec: `docs/spells/home-table.md`.

/// One thing lying on the table: today's pile of prints, the box of all photos, or a spell.
nonisolated enum TableObject: Hashable, Sendable {
    case today, allPhotos
    case spell(SpellID)
}

nonisolated enum SpellTable {
    /// The width the table is designed at; it is scaled to the screen's width.
    static let designWidth: CGFloat = 390
    /// The widest the table gets (a phone on its side); it is then centered.
    static let maxWidth: CGFloat = 520
    /// From the top of the table to the bottom of the pile, in the mockup's points.
    private static let pileReach: CGFloat = 436
    /// From the top of the table to the middle of the pile, in the mockup's points.
    private static let pileMiddle: CGFloat = 271
    /// The room an object's name and line take below it, in screen points at the usual text size.
    static let nameRoom: CGFloat = 52
    /// From under the lowest object's name down to the middle of the "Edit" button.
    static let editGap: CGFloat = 122
    /// Under the middle of the "Edit" button, so that it can scroll clear of the floating search button.
    static let footer: CGFloat = 108
    /// How close to the header a moved object may go, from the top of the table.
    static let movedTop: CGFloat = 96
    /// From the middle of one object to the middle of the next, in the mockup's points. A swipe goes that far.
    static let step: CGFloat = 210
    /// From the middle of the pile to the middle of what comes after it.
    private static let firstStep: CGFloat = 275
    /// How far the table goes on below its last object's own spot, to put things there.
    static let roomBelow: CGFloat = 300

    /// How wide the table may be where the screen is short (a phone on its side): narrow enough that
    /// the pile, with `nameRoom` points for its name, is on the screen.
    static func width(fitting height: CGFloat, nameRoom: CGFloat) -> CGFloat {
        min(maxWidth, max(0, height - nameRoom) / pileReach * designWidth)
    }

    /// An object's own spot, in the mockup's points: how far from the left its middle is, its size and its tilt
    /// in degrees. How far down it lies comes from the objects above it.
    private struct Spot {
        let object: TableObject
        let x, width, height: CGFloat
        let tilt: Double

        init(_ object: TableObject, _ x: CGFloat, _ width: CGFloat, _ height: CGFloat, _ tilt: Double) {
            self.object = object
            self.x = x
            self.width = width
            self.height = height
            self.tilt = tilt
        }

        /// From this spot's middle down to that of `next`, the one below it: `step`, or more where two tall
        /// objects would lie on each other.
        func step(to next: Spot) -> CGFloat {
            guard object != .today else { return SpellTable.firstStep }
            let shared = min(x + width / 2, next.x + next.width / 2) - max(x - width / 2, next.x - next.width / 2)
            return shared > 40 ? max(SpellTable.step, (height + next.height) / 2) : SpellTable.step
        }
    }

    /// From the top of the table to its end, left and right in turn.
    private static let spots: [Spot] = [
        Spot(.today, 195, 300, 330, 0),
        Spot(.allPhotos, 110, 178, 148, -6),
        Spot(.spell(.yearsAgoToday), 285, 118, 136, 8),
        Spot(.spell(.play), 150, 226, 140, -4),
        Spot(.spell(.silver), 112, 140, 175, -7),
        Spot(.spell(.passport), 278, 186, 215, 3),
        Spot(.spell(.peopleOverTime), 78, 78, 286, -9),
        Spot(.spell(.colorOfYear), 235, 250, 150, 5),
        Spot(.spell(.livePortraits), 92, 128, 166, -7),
        Spot(.spell(.spin), 275, 200, 152, 4),
        Spot(.spell(.lastTrip), 178, 300, 190, -3),
        Spot(.spell(.impossibleDay), 262, 172, 219, -5),
        Spot(.spell(.wideWorld), 112, 176, 169, -3),
    ]

    /// An object where it lies on a table of a given width.
    struct Place: Equatable, Sendable {
        let object: TableObject
        let center: CGPoint
        let size: CGSize
        /// Degrees, clockwise.
        let tilt: Double
        /// The center of the object's own spot, where it lies until it is moved.
        let home: CGPoint
        /// Its height in the stack of moved objects. Nil if it wasn't moved.
        let rank: Int?
    }

    struct Layout: Equatable, Sendable {
        /// From the top of the table to its end, by their own spots.
        let places: [Place]
        /// Screen points per mockup point.
        let scale: CGFloat
        /// Where moved objects can be.
        let bounds: CGRect
        /// The room for a name under an object, in screen points.
        let nameRoom: CGFloat

        /// The middle of the "Edit" button: under the lowest object and its name, wherever that was put.
        var editCenter: CGFloat {
            (places.map { $0.center.y + $0.size.height / 2 }.max() ?? 0) + nameRoom + SpellTable.editGap
        }

        /// The two axes stretch independently on a stationary table.
        var moveScale: CGSize? = nil

        func footprint(_ place: Place) -> CGSize {
            moveScale == nil ? place.size : PadTable.footprint(place.size, tilt: place.tilt)
        }

        /// A drop saves the clamped distance from home in the layout's design units.
        func moving(_ place: Place, by translation: CGSize, in moves: TableMoves) -> TableMoves {
            let center = SpellTable.clamp(
                CGPoint(x: place.center.x + translation.width, y: place.center.y + translation.height),
                size: footprint(place), in: bounds)
            let units = moveScale ?? CGSize(width: scale, height: scale)
            guard units.width > 0, units.height > 0 else { return moves }
            return moves.putting(
                place.object,
                at: CGSize(
                    width: (center.x - place.home.x) / units.width,
                    height: (center.y - place.home.y) / units.height))
        }

        func place(of object: TableObject) -> Place? { places.first { $0.object == object } }
    }

    /// Lays `objects` out on a table `width` points wide, at most `limit` and then centered. What isn't there
    /// leaves no hole. `moves` are where the user put things, from their spots.
    static func layout(
        _ objects: Set<TableObject>, width: CGFloat, limit: CGFloat = maxWidth,
        moves: TableMoves = TableMoves(), nameRoom: CGFloat = SpellTable.nameRoom
    ) -> Layout {
        let tableWidth = max(0, min(width, limit, maxWidth))
        let scale = tableWidth / designWidth
        let left = (width - tableWidth) / 2
        let shown = spots.filter { objects.contains($0.object) }
        var middles: [CGFloat] = []
        for (index, spot) in shown.enumerated() {
            middles.append(index == 0 ? pileMiddle : middles[index - 1] + shown[index - 1].step(to: spot))
        }
        let end = zip(shown, middles).map { $0.height / 2 + $1 }.max() ?? 0
        let bounds = CGRect(
            x: left, y: movedTop * scale, width: tableWidth,
            height: max(0, end + roomBelow - movedTop) * scale)
        let places = zip(shown, middles).map { spot, middle in
            let home = CGPoint(x: left + spot.x * scale, y: middle * scale)
            let size = CGSize(width: spot.width * scale, height: spot.height * scale)
            // A moved object lies where it was put, as far as the table reaches.
            let center = moves.offset(of: spot.object).map {
                clamp(CGPoint(x: home.x + $0.width * scale, y: home.y + $0.height * scale), size: size, in: bounds)
            }
            return Place(
                object: spot.object, center: center ?? home, size: size, tilt: spot.tilt, home: home,
                rank: moves.rank(of: spot.object))
        }
        return Layout(places: places, scale: scale, bounds: bounds, nameRoom: nameRoom)
    }

    // MARK: The box of prints

    /// The newest photo of up to three years, newest year first: the newest year, the oldest and one between.
    static func boxCovers(_ assets: [Asset]) -> [Asset] {
        var newest: [Int: Asset] = [:]
        for day in LibraryOrder.days(assets) {
            let year = day.key / 10_000
            for asset in day.assets where asset.isImage && !asset.isTrashed {
                if newest[year].map({ Spells.capturesNewestFirst(asset, $0) }) ?? true { newest[year] = asset }
            }
        }
        var years = newest.keys.sorted(by: >)
        if years.count > 3 { years = [years[0], years[years.count / 2], years[years.count - 1]] }
        return years.compactMap { newest[$0] }
    }
}
