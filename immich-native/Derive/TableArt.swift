import Foundation
import CoreGraphics

// Rules for what the Table's objects draw: when one may move, the radio's dial, the globe's turn,
// the color fan, the slide tray, the glass ring, the pocket watch and the route on the folded map.
// Everything here is pure. Spec: `docs/spells/home-table.md`.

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

    // MARK: The slide tray

    /// Seconds for one whole turn.
    static let trayTurn: Double = 9

    /// How far the tray has turned after `seconds`, in degrees clockwise, from 0 up to 360.
    static func trayAngle(seconds: Double) -> Double {
        seconds.truncatingRemainder(dividingBy: trayTurn) / trayTurn * 360
    }

    // MARK: The glass ring, on a sheet 200 points wide

    /// The ring's width, and the height of the band of panorama on it.
    static let ringWidth: CGFloat = 180
    static let ringBand: CGFloat = 74
    /// Points of the sheet a second.
    static let ringSpeed: Double = 14
    /// The narrowest strip, so that there is always something to slide.
    private static let ringLeastStrip: CGFloat = 250

    /// The panorama laid out flat, on the sheet. A 360° photo goes around; a panorama slides back and forth.
    struct RingStrip: Equatable, Sendable {
        /// The whole photo.
        let width, height: CGFloat
        /// Two copies lie side by side, which only a whole 360° photo can do without a seam.
        let wraps: Bool

        /// `ratio`: the photo's width divided by its height.
        init(ratio: Double, isSphere: Bool) {
            // A cropped 360° photo doesn't join up with itself, so it is treated as a panorama.
            wraps = isSphere && abs(ratio - 2) < 0.02
            let ratio = ratio.isFinite && ratio > 0 ? ratio : 1
            // As on the Wide world tile, only the middle of a 360° photo's height is worth showing.
            let band = wraps ? TableArt.ringBand / WideWorldTile.Motion.sphereBand : TableArt.ringBand
            width = max(TableArt.ringLeastStrip, band * ratio)
            height = width / ratio
        }
    }

    /// Where the strip's left edge is on the ring's near side and on its far side, `seconds` after it started
    /// from the middle. The far side moves the other way, as on a turning ring. Both are 0 or less, and far
    /// enough right to cover the ring (with the second copy, when the strip wraps).
    static func ringOffsets(seconds: Double, strip: RingStrip) -> (near: CGFloat, far: CGFloat) {
        let travel = strip.wraps ? strip.width : max(0, strip.width - ringWidth)
        guard travel > 0 else { return (0, 0) }
        let moved = CGFloat(seconds * ringSpeed) + travel / 2
        if strip.wraps {
            let step = moved.truncatingRemainder(dividingBy: travel)
            return (step - travel, -step)
        }
        let step = moved.truncatingRemainder(dividingBy: travel * 2)
        let along = step <= travel ? step : travel * 2 - step
        return (along - travel, -along)
    }

    // MARK: The pocket watch

    /// The watch's day, like Daydream's, starts at 5 AM. This many minutes have passed since then.
    static func watchMinutes(_ minute: Int) -> Int { (minute - DaydreamRules.start + 1440) % 1440 }

    /// Where the hand of the 24-hour dial points at 5 AM, in degrees clockwise from noon, which is on top.
    static let watchRest: Double = -105

    /// Where the hand points at `minute` of the day: from -105 (5 AM) clockwise up to 255.
    static func watchAngle(minute: Int) -> Double { watchRest + Double(watchMinutes(minute)) / 4 }

    /// The hand carries a sun until the dial's evening ends at 8 PM, and then a moon.
    static func watchHasMoon(angle: Double) -> Bool { angle >= 120 }

    /// The dial's ring: where each part of the day begins and ends, in degrees from noon.
    static let watchDawn: ClosedRange<Double> = -105 ... -60
    static let watchDay: ClosedRange<Double> = -60 ... 75
    static let watchEvening: ClosedRange<Double> = 75 ... 120
    static let watchNight: ClosedRange<Double> = 120 ... 255

    /// Where the hand is when each photo of the day makes way for the next: halfway between their times,
    /// the same moment as on the Bento tile. One fewer than there are photos.
    static func watchChanges(minutes: [Int]) -> [Double] {
        zip(minutes, minutes.dropFirst()).map { watchRest + Double(watchMinutes($0) + watchMinutes($1)) / 8 }
    }

    /// Seconds for the hand's sweep to `angle`. A short way is quicker, but never hurried.
    static func watchSweep(to angle: Double) -> Double { 1.2 + 2.4 * min(1, max(0, (angle - watchRest) / 360)) }

    // MARK: The route on the folded map

    /// The most corners the drawn route has.
    static let routeCorners = 24

    /// A trip's route fitted into `rect` on the paper, keeping its shape and north up, with no more corners
    /// than the dashes can show. Empty without places.
    static func route(_ places: [GeoPoint], in rect: CGRect) -> [CGPoint] {
        guard let first = places.first else { return [] }
        // Web Mercator, keeping a trip across the date line in one piece.
        var previous = first.lon
        let flat = places.map { place in
            var lon = place.lon
            while lon - previous > 180 { lon -= 360 }
            while lon - previous < -180 { lon += 360 }
            previous = lon
            let lat = min(85, max(-85, place.lat)) * .pi / 180
            return CGPoint(x: (lon + 180) / 360, y: (1 - asinh(tan(lat)) / .pi) / 2)
        }
        let xs = flat.map(\.x), ys = flat.map(\.y)
        let minX = xs.min() ?? 0, maxX = xs.max() ?? 0, minY = ys.min() ?? 0, maxY = ys.max() ?? 0
        let width = maxX - minX, height = maxY - minY
        // Stops a few meters apart would otherwise fill the paper.
        let least: CGFloat = 0.000_05
        let scale = min(rect.width / max(width, least), rect.height / max(height, least))
        let fitted = flat.map {
            CGPoint(x: rect.midX + ($0.x - minX - width / 2) * scale, y: rect.midY + ($0.y - minY - height / 2) * scale)
        }
        var tolerance: CGFloat = 3
        var line = simplified(fitted, tolerance: tolerance)
        while line.count > routeCorners {
            tolerance *= 1.5
            line = simplified(line, tolerance: tolerance)
        }
        return line
    }

    /// The line with only the corners that are more than `tolerance` off it (Ramer–Douglas–Peucker). The ends stay.
    private static func simplified(_ points: [CGPoint], tolerance: CGFloat) -> [CGPoint] {
        // Photos taken in one spot first, so that a long stay costs little.
        var near: [CGPoint] = []
        for point in points where near.last.map({ hypot(point.x - $0.x, point.y - $0.y) >= tolerance / 2 }) ?? true {
            near.append(point)
        }
        if let last = points.last, near.last != last { near.append(last) }
        guard near.count > 2 else { return near }
        var keep = [Bool](repeating: false, count: near.count)
        keep[0] = true
        keep[near.count - 1] = true
        var spans = [(0, near.count - 1)]
        while let (start, end) = spans.popLast() {
            let a = near[start], b = near[end]
            let dx = b.x - a.x, dy = b.y - a.y
            let length = dx * dx + dy * dy
            var farthest = start
            var distance: CGFloat = tolerance
            for i in (start + 1)..<max(start + 1, end) {
                let p = near[i]
                // The distance from the stretch between the two ends, also for a route that comes back.
                let t = length > 0 ? min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length)) : 0
                let off = hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
                if off > distance { (farthest, distance) = (i, off) }
            }
            if farthest != start {
                keep[farthest] = true
                spans.append((start, farthest))
                spans.append((farthest, end))
            }
        }
        return near.indices.filter { keep[$0] }.map { near[$0] }
    }
}
