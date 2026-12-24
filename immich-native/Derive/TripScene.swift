import CoreGraphics
import Foundation

/// What lies on the table of the pop-up map: one or more sheets of paper, the flights between them, and the photos
/// standing on them. Positions are on the board (`TripBoard.size`), before it is turned and laid flat.
nonisolated struct TripScene: Sendable {
    struct Sheet: Sendable {
        let board: TripBoard
        let center: CGPoint
        let scale: CGFloat
        /// The place, for a small sheet beside the main one.
        var name: String?

        func covers(_ p: CGPoint) -> Bool {
            abs(p.x - center.x) <= TripBoard.size.width / 2 * scale && abs(p.y - center.y) <= TripBoard.size.height / 2 * scale
        }

        func place(_ p: CGPoint) -> CGPoint {
            CGPoint(x: center.x + (p.x - TripBoard.size.width / 2) * scale, y: center.y + (p.y - TripBoard.size.height / 2) * scale)
        }
    }

    struct Stand: Sendable, Identifiable {
        let id: String
        let dayKey: Int
        let cover: Asset
        let count: Int
        let label: String
        let point: CGPoint
    }

    struct Flight: Sendable {
        let from, to: CGPoint
    }

    let id: String
    let sheets: [Sheet]
    let flights: [Flight]
    let stands: [Stand]

    private static let middle = CGPoint(x: TripBoard.size.width / 2, y: TripBoard.size.height / 2)
    /// More faraway parts than this would crowd the main map: one map shows everything instead.
    static let mostSideSheets = 2
    static let sideScale: CGFloat = 0.36
    /// A side sheet shows enough land around a short stop to tell where it is.
    static let sideMinimumWidthKm = 150.0
    /// Side sheets in nearly the same direction are turned apart to at least this angle.
    private static let leastAngle = 0.95

    /// The photos for a small tile: those with the most photos behind them, as long as they aren't crowded together.
    func busiest(_ limit: Int, spacing: CGFloat = 80) -> [Stand] {
        TripBoard.busiest(stands.map(\.point), counts: stands.map(\.count), limit: limit, spacing: spacing).map { stands[$0] }
    }

    /// The photos for the trip page's map. A short trip stands them all. On a longer one the days with the most photos
    /// stand, with room between them, and at least one on every sheet.
    func uncrowded(_ limit: Int = 8, spacing: CGFloat = 62) -> [Stand] {
        guard stands.count > 6 else { return stands }
        let order = stands.indices.sorted { (stands[$0].count, $1) > (stands[$1].count, $0) }
        var picked = sheets.dropFirst().compactMap { sheet in order.first { sheet.covers(stands[$0].point) } }
        for i in order where picked.count < limit && !picked.contains(i) {
            let p = stands[i].point
            if picked.allSatisfy({ hypot(stands[$0].point.x - p.x, stands[$0].point.y - p.y) >= spacing }) { picked.append(i) }
        }
        return picked.sorted().map { stands[$0] }
    }

    // MARK: The whole trip

    /// Every day of the trip. The main part is the big map; one or two faraway parts lie beside it as small sheets.
    static func whole(_ story: TripStory.Saved) -> TripScene {
        let days = story.pinDays.map { story.days[$0] }.filter { $0.cover != nil }
        let parts = story.parts
        guard (2...(mostSideSheets + 1)).contains(parts.count), let main = mainPart(parts) else {
            let sheet = Sheet(board: TripBoard(story), center: middle, scale: 1)
            // The board has a pin for every day with a place, with or without a cover.
            let stands = zip(story.pinDays, sheet.board.pins).compactMap { stand(story.days[$0], at: $1) }
            return TripScene(id: "whole", sheets: [sheet], flights: [], stands: stands)
        }

        var partOf: [GeoPoint: Int] = [:]
        for (i, part) in parts.enumerated() { for asset in part.assets { if let p = Spells.geoPoint(asset) { partOf[p] = i } } }
        let daysIn = parts.indices.map { i in days.filter { $0.point.flatMap { partOf[$0] } == i } }
        let boards = parts.indices.map { i -> TripBoard in
            let located = parts[i].assets.filter { Spells.geoPoint($0) != nil }
            let route = located.compactMap(Spells.geoPoint), routeDays = located.map { LocalClock.dayKey($0.localDate) }
            // A day on this part has a place, or it wouldn't be here.
            let points = daysIn[i].compactMap(\.point)
            return TripBoard(points: points.isEmpty ? Array(route.prefix(1)) : points, route: route,
                             pointDays: points.isEmpty ? Array(routeDays.prefix(1)) : daysIn[i].map(\.dayKey), routeDays: routeDays,
                             minimumWidthKm: i == main ? TripBoard.minimumWidthKm : sideMinimumWidthKm)
        }
        var sheets = arrange(boards, main: main)
        for i in parts.indices where i != main { sheets[i].name = parts[i].name }

        var stands: [Stand] = []
        for i in parts.indices {
            if daysIn[i].isEmpty, let pin = boards[i].pins.first, let cover = TripStory.cover(of: parts[i].assets) {
                // A stop without a day of its own, like a few hours between flights.
                stands.append(Stand(id: "part\(i)", dayKey: LocalClock.dayKey(cover.localDate), cover: cover, count: parts[i].assets.count,
                                    label: "\(parts[i].name), \(SpellSubtitle.photoCount(parts[i].assets.count))", point: sheets[i].place(pin)))
            }
            stands += zip(daysIn[i], boards[i].pins).compactMap { stand($0, at: sheets[i].place($1)) }
        }
        let flights = parts.indices.filter { $0 != main }.map { i in
            // From the end of the earlier part to the start of the later one.
            let (a, b) = i < main ? (i, main) : (main, i)
            return Flight(from: sheets[a].place(boards[a].pins.last ?? middle), to: sheets[b].place(boards[b].pins.first ?? middle))
        }
        return TripScene(id: "whole", sheets: [sheets[main]] + parts.indices.filter { $0 != main }.map { sheets[$0] },
                         flights: flights, stands: stands.sorted { ($0.dayKey, $0.id) < ($1.dayKey, $1.id) })
    }

    private static func stand(_ day: TripStory.Saved.Day, at point: CGPoint) -> Stand? {
        day.cover.map { Stand(id: "day\(day.dayKey)", dayKey: day.dayKey, cover: $0, count: day.assets.count, label: day.accessibilityLabel, point: point) }
    }

    /// The part with the most days, then the most photos.
    static func mainPart(_ parts: [TripSuggestions.Part]) -> Int? {
        parts.indices.max { a, b in
            func rank(_ i: Int) -> (Int, Int, Int) {
                (Set(parts[i].assets.map { LocalClock.dayKey($0.localDate) }).count, parts[i].assets.count, -i)
            }
            return rank(a) < rank(b)
        }
    }

    /// The main sheet with the others around it in their real directions, made to fit the board together.
    static func arrange(_ boards: [TripBoard], main: Int) -> [Sheet] {
        let size = TripBoard.size, gap: CGFloat = 16
        func center(_ i: Int) -> CGPoint {
            let world = boards[i].world
            return CGPoint(x: world.x + world.width / 2, y: world.y + world.height / 2)
        }
        let others = boards.indices.filter { $0 != main }
        var angles = others.map { i -> Double in
            var dx = center(i).x - center(main).x
            // The short way around the world.
            if dx > 0.5 { dx -= 1 } else if dx < -0.5 { dx += 1 }
            return atan2(center(i).y - center(main).y, dx)
        }
        if angles.count == 2 {
            let apart = atan2(sin(angles[1] - angles[0]), cos(angles[1] - angles[0]))
            if abs(apart) < leastAngle {
                let push = (leastAngle - abs(apart)) / 2 * (apart < 0 ? -1 : 1)
                angles[0] -= push
                angles[1] += push
            }
        }
        var centers = Array(repeating: CGPoint.zero, count: boards.count)
        for (i, angle) in zip(others, angles) {
            // Far enough out that the two boxes clear each other.
            let reachX = size.width / 2 * (1 + sideScale) + gap, reachY = size.height / 2 * (1 + sideScale) + gap
            let distance = min(reachX / max(0.001, abs(cos(angle))), reachY / max(0.001, abs(sin(angle))))
            centers[i] = CGPoint(x: cos(angle) * distance, y: sin(angle) * distance)
        }
        let scales = boards.indices.map { $0 == main ? 1 : sideScale }
        let boxes = boards.indices.map { i in
            CGRect(x: centers[i].x - size.width * scales[i] / 2, y: centers[i].y - size.height * scales[i] / 2,
                   width: size.width * scales[i], height: size.height * scales[i])
        }
        let all = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }
        let fit = min(1, size.width / all.width, size.height / all.height)
        return boards.indices.map { i in
            Sheet(board: boards[i], center: CGPoint(x: middle.x + (centers[i].x - all.midX) * fit, y: middle.y + (centers[i].y - all.midY) * fit),
                  scale: scales[i] * fit)
        }
    }

    // MARK: One day

    static let dayMinimumWidthKm = 5.0
    static let mostStops = 5

    /// One day up close, with a photo at each of its main stops. Nil when the day has no place, or was spread over so
    /// much of the trip that a closer look would show nearly the same map.
    static func day(_ day: TripStory.Saved.Day, planeIDs: Set<String>, in whole: TripScene) -> TripScene? {
        let located = day.assets.filter { !planeIDs.contains($0.id) }.sorted(by: TripSuggestions.chronological)
            .compactMap { asset in Spells.geoPoint(asset).map { (asset: asset, point: $0) } }
        guard !located.isEmpty, let sheet = whole.sheets.first else { return nil }
        let route = located.map(\.point)
        let width = TripBoard(points: [], route: route, minimumWidthKm: dayMinimumWidthKm).widthKm
        guard width < sheet.board.widthKm * 0.7 || whole.sheets.count > 1 else { return nil }

        // A stop is everything within a sixth of the map of its first photo.
        var stops: [(point: GeoPoint, assets: [Asset])] = []
        for (asset, point) in located {
            if let i = stops.firstIndex(where: { $0.point.distanceKm(to: point) <= width / 6 }) { stops[i].assets.append(asset) } else { stops.append((point, [asset])) }
        }
        let kept = stops.indices.sorted { (stops[$0].assets.count, $1) > (stops[$1].assets.count, $0) }.prefix(mostStops).sorted().map { stops[$0] }
        let covers = kept.map { TripStory.cover(of: $0.assets) ?? $0.assets[0] }
        let board = TripBoard(points: covers.compactMap(Spells.geoPoint), route: route, minimumWidthKm: dayMinimumWidthKm)
        let stands = kept.indices.map { i in
            let count = kept[i].assets.count
            let name = covers[i].city ?? "Stop \(i + 1)"
            return Stand(id: "stop\(i)", dayKey: day.dayKey, cover: covers[i], count: count,
                         label: "\(name), \(LocalClock.string(covers[i].localDate, .time)), \(SpellSubtitle.photoCount(count))", point: board.pins[i])
        }
        return TripScene(id: "day\(day.dayKey)", sheets: [Sheet(board: board, center: middle, scale: 1)], flights: [], stands: stands)
    }
}

/// All trips by year, newest first, in rows of `columns`. A trip belongs to the year it started in.
nonisolated struct TripShelf: Equatable, Sendable {
    struct Row: Equatable, Sendable, Identifiable {
        enum Content: Equatable, Sendable {
            case year(Int)
            case trips([SavedTrip])
        }
        let id: String
        let year: Int
        let content: Content
    }

    let rows: [Row]
    let years: [Int]
    /// "10 trips · 70 days away"
    let summary: String

    init(_ trips: [SavedTrip], columns: Int) {
        let byYear = Dictionary(grouping: trips) { $0.startDay / 10000 }
        years = byYear.keys.sorted(by: >)
        rows = years.flatMap { year -> [Row] in
            let trips = (byYear[year] ?? []).sorted { SavedTrip.precedes($1, $0) }
            return [Row(id: Self.id(of: year), year: year, content: .year(year))] + stride(from: 0, to: trips.count, by: max(1, columns)).map { i in
                Row(id: trips[i].id.uuidString, year: year, content: .trips(Array(trips[i..<min(trips.count, i + max(1, columns))])))
            }
        }
        // Trips can overlap: a day away counts once.
        let days = trips.reduce(into: Set<Int>()) { days, trip in
            let first = LocalClock.daysBetween(LocalClock.dateFromDayKey(20000101), trip.start)
            days.formUnion(first..<(first + max(1, trip.days)))
        }.count
        summary = "\(trips.count) \(trips.count == 1 ? "trip" : "trips") · \(days.formatted()) \(days == 1 ? "day" : "days") away"
    }

    static func id(of year: Int) -> String { "year-\(year)" }

    /// The row that has a trip.
    func row(of id: UUID) -> String? {
        rows.first { if case .trips(let trips) = $0.content { trips.contains { $0.id == id } } else { false } }?.id
    }

    /// The year at the top of the screen.
    func year(showing visible: Set<String>) -> Int? { rows.first { visible.contains($0.id) }?.year ?? years.first }

    func newest(in year: Int?) -> SavedTrip? {
        rows.lazy.compactMap { row -> SavedTrip? in
            if row.year == year, case .trips(let trips) = row.content { trips.first } else { nil }
        }.first
    }
}

typealias TripStripMap = MonthStripMap<UUID>

nonisolated extension MonthStripMap where ID == UUID {
    /// A mark for each trip.
    init(_ trips: [SavedTrip]) {
        self.init(marks: trips.sorted { ($0.startDay, $0.endDay) < ($1.startDay, $1.endDay) }.map { trip in
            (trip.id, trip.startDay / 100, "\(trip.name) · \(LocalClock.string(trip.start, .monthYear))")
        })
    }
}

/// Where things sit on a month strip: months in order with a mark for each of them, oldest on the left.
/// Shared by Trips and Wide world.
nonisolated struct MonthStripMap<ID: Hashable & Sendable>: Equatable, Sendable {
    struct Stop: Equatable, Sendable {
        let id: ID
        let x: CGFloat
        /// "Sicily · Sep 2026"
        let label: String
    }

    /// Longer quiet stretches are shortened to this many months.
    static var mostEmptyMonths: Int { 6 }

    let ticks: [MonthStripTick]
    let stops: [Stop]
    var end: CGFloat { stops.last?.x ?? 0 }

    /// `marks` run oldest first; `month` is a month key (yyyymm).
    init(marks: [(id: ID, month: Int, label: String)]) {
        var ticks: [MonthStripTick] = []
        var stops: [Stop] = []
        var x: CGFloat = 0
        func add(_ month: Int, marked: Bool) {
            let startsYear = ticks.last.map { $0.month / 100 != month / 100 } ?? true
            if !ticks.isEmpty { x += MonthStripTick.slot + (startsYear ? MonthStripTick.yearGap : 0) }
            ticks.append(MonthStripTick(month: month, x: x, startsYear: startsYear, marked: marked))
        }
        for (id, month, label) in marks {
            if let last = ticks.last, last.month == month {
                // Another one in the same month gets its own mark.
                x += MonthStripTick.slot
                ticks.append(MonthStripTick(month: month, x: x, startsYear: false, marked: true))
            } else {
                if let last = ticks.last {
                    let empty = Self.months(after: last.month, before: month)
                    let half = Self.mostEmptyMonths / 2
                    for quiet in empty.count > Self.mostEmptyMonths ? Array(empty.prefix(half) + empty.suffix(half)) : empty { add(quiet, marked: false) }
                }
                add(month, marked: true)
            }
            stops.append(Stop(id: id, x: x, label: label))
        }
        self.ticks = ticks
        self.stops = stops
    }

    /// A finger that moved the strip less than this was flicking, not looking for a trip far away.
    static var flickTravel: CGFloat { 110 }
    /// A fling that would carry the strip this much further is a flick.
    static var flickFling: CGFloat { 24 }

    /// The trip to settle on after a drag from trip `index`. A flick always goes to the next trip that way, however far
    /// away or close it is; a longer drag to the trip nearest to where the finger let go.
    func landing(from index: Int, current: CGFloat, rest: CGFloat) -> Int? {
        guard stops.indices.contains(index) else { return nearest(current) }
        let travel = current - stops[index].x, fling = rest - current
        // At the end of the strip there is nowhere to fling to, only the way the finger went.
        let toward = abs(fling) >= Self.flickFling ? fling : (current <= 0 || current >= end ? travel : 0)
        guard abs(travel) < Self.flickTravel, toward != 0 else { return nearest(current) }
        return min(stops.count - 1, max(0, index + (toward > 0 ? 1 : -1)))
    }

    /// A tap beside the marker goes at least one trip that way.
    func tapped(from index: Int, at x: CGFloat) -> Int? {
        guard let near = nearest(x), near == index else { return nearest(x) }
        let away = x - stops[index].x
        return abs(away) < 22 ? index : min(stops.count - 1, max(0, index + (away > 0 ? 1 : -1)))
    }

    /// The strip position part of the way between two marks: 1.5 is halfway from the second to the third.
    func x(at place: Double) -> CGFloat {
        guard !stops.isEmpty else { return 0 }
        let place = min(Double(stops.count - 1), max(0, place)), from = Int(place), to = min(stops.count - 1, from + 1)
        return stops[from].x + (stops[to].x - stops[from].x) * (place - Double(from))
    }

    /// The other way around.
    func place(at x: CGFloat) -> Double {
        guard let to = stops.firstIndex(where: { $0.x >= x }) else { return Double(max(0, stops.count - 1)) }
        guard to > 0 else { return 0 }
        return Double(to - 1) + (x - stops[to - 1].x) / (stops[to].x - stops[to - 1].x)
    }

    func nearest(_ x: CGFloat) -> Int? { stops.indices.min { abs(stops[$0].x - x) < abs(stops[$1].x - x) } }

    private static func months(after a: Int, before b: Int) -> [Int] {
        let from = a / 100 * 12 + a % 100, to = b / 100 * 12 + b % 100 - 2
        return from <= to ? (from...to).map { $0 / 12 * 100 + $0 % 12 + 1 } : []
    }
}

/// One mark on a month strip.
nonisolated struct MonthStripTick: Equatable, Sendable {
    /// Space between month ticks, and the extra space before each new year.
    static let slot: CGFloat = 14
    static let yearGap: CGFloat = 12

    /// The month key (yyyymm).
    let month: Int
    let x: CGFloat
    /// Taller, and labeled with the year.
    let startsYear: Bool
    var marked = false
}
