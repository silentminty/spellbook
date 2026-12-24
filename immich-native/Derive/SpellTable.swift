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
    /// The mockup's numbers count from the top of the screen. The table starts below the status bar.
    static let designTop: CGFloat = 54
    /// Room under the last row for the "Arrange" button and the floating search button.
    static let footer: CGFloat = 160
    /// The least scrolling each object gets to itself when only a few are on the table.
    static let scrollStep: CGFloat = 60
    /// How far the two objects of a row stand apart in reading order, so each gets its turn.
    private static let pairStep: CGFloat = 40

    /// An object's own spot, in the mockup's points: its center, size and tilt in degrees.
    private struct Spot {
        let object: TableObject
        let x, y, width, height: CGFloat
        let tilt: Double

        init(_ object: TableObject, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ tilt: Double) {
            self.object = object
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            self.tilt = tilt
        }
    }

    /// A row of one or two objects, left first. It reaches from the row above down to `bottom`.
    private struct Row {
        let bottom: CGFloat
        let spots: [Spot]
    }

    private static let rows: [Row] = [
        Row(bottom: 520, spots: [Spot(.today, 195, 325, 300, 330, 0)]),
        Row(bottom: 745, spots: [Spot(.allPhotos, 112, 625, 178, 148, -3), Spot(.spell(.yearsAgoToday), 300, 640, 118, 136, 5)]),
        Row(bottom: 965, spots: [Spot(.spell(.play), 142, 855, 226, 140, -4), Spot(.spell(.silver), 320, 850, 104, 130, 10)]),
        Row(bottom: 1290, spots: [Spot(.spell(.peopleOverTime), 84, 1140, 78, 286, -7), Spot(.spell(.passport), 272, 1120, 186, 215, 3)]),
        Row(bottom: 1505, spots: [Spot(.spell(.colorOfYear), 205, 1400, 250, 150, -4)]),
        Row(bottom: 1720, spots: [Spot(.spell(.livePortraits), 82, 1615, 128, 166, -5), Spot(.spell(.spin), 262, 1600, 200, 152, 4)]),
        Row(bottom: 1960, spots: [Spot(.spell(.lastTrip), 190, 1835, 300, 190, 0)]),
        Row(bottom: 2220, spots: [Spot(.spell(.impossibleDay), 80, 2060, 136, 136, 0), Spot(.spell(.wideWorld), 228, 2040, 140, 91, -3)]),
    ]

    /// An object where it lies on a table of a given width.
    struct Place: Equatable, Sendable {
        let object: TableObject
        let center: CGPoint
        let size: CGSize
        /// Degrees, clockwise.
        let tilt: Double
    }

    struct Layout: Equatable, Sendable {
        /// From the top row to the bottom row, left before right.
        let places: [Place]
        /// From the top of the table to the end of its last row.
        let height: CGFloat
        /// Screen points per mockup point.
        let scale: CGFloat
        /// For each of `places`, the reading height that wakes it. Strictly increasing.
        let stops: [CGFloat]

        func place(of object: TableObject) -> Place? { places.first { $0.object == object } }

        /// The height of everything that scrolls. With only a few objects it still scrolls far enough
        /// for each of them to have a turn.
        func contentHeight(viewport: CGFloat) -> CGFloat {
            max(height + SpellTable.footer, viewport + CGFloat(max(0, places.count - 1)) * SpellTable.scrollStep)
        }

        /// The height on the table that is being read, `offset` points from the top: the first
        /// object's at the top of the page, the last object's at the end.
        func readingHeight(offset: CGFloat, viewport: CGFloat) -> CGFloat {
            guard let first = stops.first, let last = stops.last else { return 0 }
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

    /// Lays `objects` out on a table `width` points wide. A row with one object has it in the middle,
    /// and a row with none closes up. `reserved` objects aren't on the table yet but keep their room,
    /// so that nothing moves when they arrive.
    static func layout(_ objects: Set<TableObject>, width: CGFloat, reserving reserved: Set<TableObject> = []) -> Layout {
        let tableWidth = min(width, maxWidth)
        let scale = max(0, tableWidth) / designWidth
        let left = (width - tableWidth) / 2
        var places: [Place] = []
        var stops: [CGFloat] = []
        /// How far the rows from here on have moved up.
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
            let rowStop = row.spots.map(\.y).reduce(0, +) / CGFloat(row.spots.count)
            for (index, spot) in shown.enumerated() {
                let alone = taken.count == 1
                places.append(Place(
                    object: spot.object,
                    center: CGPoint(x: left + (alone ? designWidth / 2 : spot.x) * scale,
                                    y: (spot.y - closed - designTop) * scale),
                    size: CGSize(width: spot.width * scale, height: spot.height * scale),
                    tilt: spot.tilt))
                let stop = shown.count == 1 ? (alone ? spot.y : rowStop) : rowStop + (index == 0 ? -pairStep : pairStep)
                stops.append((stop - closed - designTop) * scale)
            }
            top = row.bottom
        }
        return Layout(places: places, height: (top - closed - designTop) * scale, scale: scale, stops: stops)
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
