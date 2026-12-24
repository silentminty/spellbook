import Foundation
import CoreGraphics

// Rules for Home's Table layout: where each object lies, which one is awake, and which photos
// the box of prints holds. Everything here is pure. Spec: `docs/spells/home-table.md`.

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
    /// The mockup's numbers count from the top of the screen. The table starts below the status bar.
    static let designTop: CGFloat = 54
    /// The room an object's name and line take below it, in screen points at the usual text size.
    static let nameRoom: CGFloat = 52
    /// From under the lowest object's name down to the middle of the "Edit" button.
    static let editGap: CGFloat = 122
    /// Under the middle of the "Edit" button, so that it can scroll clear of the floating search button.
    static let footer: CGFloat = 108
    /// The least scrolling each object gets to itself when only a few are on the table.
    static let scrollStep: CGFloat = 60
    /// How long the last object keeps the light before the page ends, in the mockup's points.
    private static let lastTurn: CGFloat = 150
    /// How close to the header a moved object may go, from the top of the table.
    static let movedTop: CGFloat = 96
    /// The least that keeps two objects' turns apart when they lie at the same height.
    private static let stopGap: CGFloat = 60

    /// How wide the table may be where the screen is short (a phone on its side): narrow enough that
    /// the pile, with `nameRoom` points for its name, is on the screen.
    static func width(fitting height: CGFloat, nameRoom: CGFloat) -> CGFloat {
        min(maxWidth, max(0, height - nameRoom) / pileReach * designWidth)
    }

    /// An object's own spot, in the mockup's points: its center, size and tilt in degrees.
    private struct Spot {
        let object: TableObject
        let x, y, width, height: CGFloat
        let tilt: Double
        /// How it lies when it is alone in its row, where that is different.
        let alone: Alone?

        struct Alone {
            let y, width, height: CGFloat
            /// How much taller the row is then.
            var growth: CGFloat = 0
        }

        init(_ object: TableObject, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ tilt: Double,
             alone: Alone? = nil) {
            self.object = object
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            self.tilt = tilt
            self.alone = alone
        }
    }

    /// A row of one or two objects, left first. It reaches from the row above down to `bottom`.
    ///
    /// Two objects zig-zag: the right one lies `drop` lower than its spot, about halfway down the left one,
    /// and the row is `growth` taller. A lone object stays at its spot,
    /// or has one of its own (`Spot.alone`).
    private struct Row {
        let bottom: CGFloat
        var drop: CGFloat = 0
        var growth: CGFloat = 0
        let spots: [Spot]
    }

    private static let rows: [Row] = [
        Row(bottom: 520, spots: [Spot(.today, 195, 325, 300, 330, 0)]),
        Row(bottom: 745, drop: 75, growth: 65, spots: [Spot(.allPhotos, 112, 625, 178, 148, -3), Spot(.spell(.yearsAgoToday), 300, 640, 118, 136, 5)]),
        Row(bottom: 965, drop: 95, growth: 30, spots: [Spot(.spell(.play), 142, 855, 226, 140, -4), Spot(.spell(.silver), 320, 850, 104, 130, 10,
                                                      alone: .init(y: 870, width: 150, height: 188, growth: 45))]),
        Row(bottom: 1290, drop: 130, growth: 80, spots: [Spot(.spell(.peopleOverTime), 84, 1140, 78, 286, -7), Spot(.spell(.passport), 272, 1120, 186, 215, 3)]),
        Row(bottom: 1505, spots: [Spot(.spell(.colorOfYear), 205, 1400, 250, 150, -4)]),
        // Low enough that the projector's beam falls on bare table, below the frame.
        Row(bottom: 1720, drop: 170, growth: 160, spots: [Spot(.spell(.livePortraits), 82, 1615, 128, 166, -5), Spot(.spell(.spin), 262, 1600, 200, 152, 4)]),
        Row(bottom: 1960, spots: [Spot(.spell(.lastTrip), 190, 1835, 300, 190, 0)]),
        Row(bottom: 2220, drop: 200, growth: 130, spots: [Spot(.spell(.impossibleDay), 92, 2142, 150, 300, -7,
                                                               alone: .init(y: 2142, width: 150, height: 300, growth: 130)),
                                                          Spot(.spell(.wideWorld), 282, 2040, 140, 91, -3)]),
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
        /// From the top row to the bottom row, left before right.
        let places: [Place]
        /// From the top of the table to the end of its last row.
        let height: CGFloat
        /// Screen points per mockup point.
        let scale: CGFloat
        /// For each of `places`, the reading height that wakes it. No two are the same; they increase
        /// along `places` until something is moved.
        let stops: [CGFloat]
        /// The reading heights from the top of the page to its end. Nil on an empty table.
        let reading: ClosedRange<CGFloat>?
        /// Where moved objects can be.
        let bounds: CGRect
        /// The room for a name under an object, in screen points.
        let nameRoom: CGFloat

        /// The middle of the "Edit" button: under the lowest object and its name, wherever that was put.
        var editCenter: CGFloat {
            (places.map { $0.center.y + $0.size.height / 2 }.max() ?? height) + nameRoom + SpellTable.editGap
        }

        func place(of object: TableObject) -> Place? { places.first { $0.object == object } }

        /// The height of everything that scrolls. With only a few objects it still scrolls far enough
        /// for each of them to have a turn.
        func contentHeight(viewport: CGFloat) -> CGFloat {
            max(max(height, editCenter) + SpellTable.footer, viewport + CGFloat(max(0, places.count - 1)) * SpellTable.scrollStep)
        }

        /// The height on the table that is being read, `offset` points from the top: the highest
        /// object's at the top of the page, a little past the lowest object's at the end.
        func readingHeight(offset: CGFloat, viewport: CGFloat) -> CGFloat {
            guard let first = reading?.lowerBound, let last = reading?.upperBound else { return 0 }
            let range = contentHeight(viewport: viewport) - viewport
            let progress = range > 0 ? min(1, max(0, offset / range)) : 0
            return first + (last - first) * progress
        }

        /// The object nearest the reading height. Nil on an empty table.
        func awake(offset: CGFloat, viewport: CGFloat) -> TableObject? {
            let reading = readingHeight(offset: offset, viewport: viewport)
            return places.indices.min { abs(stops[$0] - reading) < abs(stops[$1] - reading) }.map { places[$0].object }
        }
    }

    /// Lays `objects` out on a table `width` points wide, at most `limit` and then centered. A row with two zig-zags, one with one has it in the middle,
    /// and a row with none closes up. `reserved` objects aren't on the table yet but keep their room,
    /// so that nothing moves when they arrive. `moves` are where the user put things, from their spots.
    static func layout(_ objects: Set<TableObject>, width: CGFloat, limit: CGFloat = maxWidth,
                       reserving reserved: Set<TableObject> = [],
                       moves: TableMoves = TableMoves(), nameRoom: CGFloat = SpellTable.nameRoom) -> Layout {
        let tableWidth = min(width, limit, maxWidth)
        let scale = max(0, tableWidth) / designWidth
        let left = (width - tableWidth) / 2
        var places: [Place] = []
        var stops: [CGFloat] = []
        /// How far the rows from here on have moved up; less than 0 is down.
        var closed: CGFloat = 0
        var top = designTop
        for row in rows {
            let taken = row.spots.filter { objects.contains($0.object) || reserved.contains($0.object) }
            guard !taken.isEmpty else {
                closed += row.bottom - top
                top = row.bottom
                continue
            }
            let shown = taken.filter { objects.contains($0.object) }
            // Also while the neighbor is only reserved, so that nothing moves when it arrives.
            let zigzags = taken.count == 2
            for spot in shown {
                let alone = zigzags ? nil : spot.alone
                let y = (alone?.y ?? spot.y) + (zigzags && spot.object == row.spots[1].object ? row.drop : 0)
                let home = CGPoint(x: left + (zigzags ? spot.x : designWidth / 2) * scale,
                                   y: (y - closed - designTop) * scale)
                places.append(Place(object: spot.object, center: home,
                                    size: CGSize(width: (alone?.width ?? spot.width) * scale,
                                                 height: (alone?.height ?? spot.height) * scale),
                                    tilt: spot.tilt, home: home, rank: moves.rank(of: spot.object)))
                stops.append(home.y)
            }
            closed -= zigzags ? row.growth : taken[0].alone?.growth ?? 0
            top = row.bottom
        }
        let height = (top - closed - designTop) * scale
        let bounds = CGRect(x: left, y: movedTop * scale, width: tableWidth, height: max(0, height - movedTop * scale))
        let own = stops
        // A moved object lies where it was put, as far as the table reaches, and wakes there.
        for (index, place) in places.enumerated() {
            guard let offset = moves.offset(of: place.object) else { continue }
            let center = clamp(CGPoint(x: place.home.x + offset.width * scale, y: place.home.y + offset.height * scale),
                               size: place.size, in: bounds)
            places[index] = Place(object: place.object, center: center, size: place.size, tilt: place.tilt,
                                  home: place.home, rank: place.rank)
            stops[index] += center.y - place.home.y
        }
        // Objects that now lie at one height still take turns: spread from the top down, then, where that
        // ran past the table's end, from the bottom up.
        let order = stops.indices.sorted { (stops[$0], $0) < (stops[$1], $1) }
        for (above, below) in zip(order, order.dropFirst()) {
            stops[below] = max(stops[below], stops[above] + stopGap * scale)
        }
        var limit = height
        for index in order.reversed() {
            stops[index] = min(stops[index], limit)
            limit = stops[index] - stopGap * scale
        }
        var reading: ClosedRange<CGFloat>?
        if let first = stops.min(), let last = stops.max(), let ownFirst = own.min(), let ownLast = own.max() {
            // The last object has the light from halfway its neighbor above; the page goes on until it had its turn.
            let lowest = stops.sorted().suffix(2)
            let had = lowest.count == 2 ? (last - lowest.first!) / 2 : 0
            let end = min(height, last + max(0, lastTurn * scale - had))
            reading = min(first, ownFirst)...max(end, ownLast)
        }
        return Layout(places: places, height: height, scale: scale, stops: stops, reading: reading, bounds: bounds,
                      nameRoom: nameRoom)
    }

    // MARK: The box of prints

    /// The newest photo of up to three years, newest year first: the newest year, the oldest and one between.
    static func boxCovers(_ assets: [Asset]) -> [Asset] {
        var newest: [Int: Asset] = [:]
        for asset in assets where asset.isImage && !asset.isTrashed {
            let year = LocalClock.year(asset.localDate)
            if newest[year].map({ Spells.capturesNewestFirst(asset, $0) }) ?? true { newest[year] = asset }
        }
        var years = newest.keys.sorted(by: >)
        if years.count > 3 { years = [years[0], years[years.count / 2], years[years.count - 1]] }
        return years.compactMap { newest[$0] }
    }
}
