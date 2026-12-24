import Foundation
import CoreGraphics

// Rules for what the Table's objects draw: when one may move, the radio's dial, the globe's turn
// and the color fan. Everything here is pure. Spec: `docs/spells/home-table.md`.

/// How an object on the table is: the one value that says what it draws and whether it may move.
nonisolated enum TableWake: Equatable, Sendable {
    /// A finished still picture that does no work.
    case asleep
    /// Lit and open, without movement: Reduce Motion is on, or something covers Home.
    case still
    /// Lit, open and moving.
    case moving

    /// `lit`: the light is on the object. `uncovered`: Home is on top, the app is active and nothing covers it.
    init(lit: Bool, uncovered: Bool, reduceMotion: Bool) {
        self = !lit ? .asleep : uncovered && !reduceMotion ? .moving : .still
    }

    /// The object shows its open state.
    var isOpen: Bool { self != .asleep }
    var moves: Bool { self == .moving }
}

nonisolated enum TableArt {
    // MARK: The radio's dial, on a sheet 230 points wide

    /// Where the needle stands while the radio is off.
    static let dialRest: CGFloat = 61.5
    /// The centers of the first and the last year on the dial.
    static let dialEnds: ClosedRange<CGFloat> = 40...190

    /// Up to five of the library's years, oldest first: both ends, and whole steps from the oldest between them.
    /// A step that would crowd the newest year is left out.
    static func dialYears(_ years: ClosedRange<Int>) -> [Int] {
        let span = years.upperBound - years.lowerBound
        guard span > 0 else { return [years.lowerBound] }
        let step = (span + 3) / 4
        return Array(stride(from: years.lowerBound, through: years.upperBound - step, by: step)) + [years.upperBound]
    }

    /// Where a year lies on the dial. A library of one year has it in the middle.
    static func dialX(year: Int, in years: ClosedRange<Int>) -> CGFloat {
        let span = years.upperBound - years.lowerBound
        let fraction = span > 0 ? CGFloat(min(span, max(0, year - years.lowerBound))) / CGFloat(span) : 0.5
        return dialEnds.lowerBound + fraction * (dialEnds.upperBound - dialEnds.lowerBound)
    }

    // MARK: The globe

    /// Seconds for one whole turn.
    static let globeTurn: Double = 60

    /// The longitude in the middle of the globe after it has turned for `seconds` from `rest`.
    /// The earth turns eastward: what is in front moves to the right.
    static func globeLongitude(rest: Double, seconds: Double) -> Double {
        AtlasProjection.wrappedLongitude(rest - 360 * seconds / globeTurn)
    }

    /// How far to slide the flat map so that `longitude` is in the middle of the globe. The map's left edge is
    /// 180° west, `worldWidth` is its width for 360° (twice the globe's diameter) and it repeats east of that.
    /// Always from `-worldWidth` to 0.
    static func globeOffset(longitude: Double, worldWidth: CGFloat) -> CGFloat {
        // The globe's left edge shows the longitude a quarter turn west of the middle.
        var west = (longitude + 90).truncatingRemainder(dividingBy: 360)
        if west < 0 { west += 360 }
        return -CGFloat(west / 360) * worldWidth
    }

    /// One light on the globe.
    struct Light: Equatable, Sendable {
        let point: GeoPoint
        let count: Int
    }

    /// The library's lights as the whole earth shows them, without walking the photos under them.
    static func globeLights(_ library: Atlas.Library) -> [Light] {
        var lights: [Light] = []
        func visit(_ id: Int) {
            let group = library.groups[id]
            if group.level <= Atlas.openingLevel {
                lights.append(Light(point: group.point, count: group.count))
            } else {
                for child in group.children { visit(child) }
            }
        }
        for root in library.roots { visit(root) }
        return lights
    }

    // MARK: The color fan

    /// A month's chip, in degrees from upright: bunched together when closed, spread when open.
    static func fanAngle(month index: Int, open: Bool) -> Double {
        open ? -72 + Double(index) * 13 : -22 + Double(index) * 4
    }
}
