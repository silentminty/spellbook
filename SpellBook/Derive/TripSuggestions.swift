import Foundation

/// A Cartesian grid on the sphere avoids special cases at the poles and date line.
private nonisolated struct TripCell: Hashable {
    var x: Int
    var y: Int
    var z: Int

    init(_ point: GeoPoint, width: Double) {
        let lat = point.lat * .pi / 180, lon = point.lon * .pi / 180
        x = Int(floor(6371 * cos(lat) * cos(lon) / width))
        y = Int(floor(6371 * cos(lat) * sin(lon) / width))
        z = Int(floor(6371 * sin(lat) / width))
    }

    func nearby(_ visit: (Self) -> Bool) -> Bool {
        for dx in -1...1 {
            for dy in -1...1 {
                for dz in -1...1 {
                    var cell = self
                    cell.x += dx
                    cell.y += dy
                    cell.z += dz
                    if visit(cell) { return true }
                }
            }
        }
        return false
    }
}

nonisolated enum TripSuggestions {
    struct Library: Sendable {
        let byDay: [Int: [Asset]]
        let usual: Set<String>
        let planeCandidates: Set<String>
    }

    struct Part: Sendable {
        let assets: [Asset]
        let name: String
        let countries: [String]
        let onTheWay: Bool
    }

    struct Suggestion: Identifiable, Sendable {
        let startDay: Int
        let endDay: Int
        let name: String
        let parts: [Part]
        let count: Int
        let cover: Asset?
        var id: String { "\(startDay)-\(endDay)" }
        var year: Int { startDay / 10000 }
    }

    /// Hidden by dates, not by id: a suggestion whose dates grew by a day stays hidden.
    static func isHidden(startDay: Int, endDay: Int, hidden: Set<String>) -> Bool {
        hidden.contains { id in
            let days = id.split(separator: "-").compactMap { Int($0) }
            return days.count == 2 && days[0] <= endDay && days[1] >= startDay
        }
    }

    static func chronological(_ lhs: Asset, _ rhs: Asset) -> Bool {
        (lhs.fileCreatedAt, lhs.id) < (rhs.fileCreatedAt, rhs.id)
    }

    @concurrent static func prepare(_ assets: [Asset]) async -> Library {
        var days: [Int: [Asset]] = [:]
        var located: [Fix] = []
        for day in LibraryOrder.days(LibraryOrder.sorted(LibraryOrder.outsideTrash(assets))).reversed() {
            let photos = day.assets.sorted(by: chronological)
            days[day.key] = photos
            for photo in photos {
                if let point = Spells.geoPoint(photo) { located.append(Fix(asset: photo, point: point)) }
            }
        }
        // The days follow each other by the clock on the wall. After a flight that can differ from the order in time.
        if !located.indices.dropFirst().allSatisfy({ !chronological(located[$0].asset, located[$0 - 1].asset) }) {
            located.sort { chronological($0.asset, $1.asset) }
        }
        return Library(byDay: days, usual: usualPlaces(located), planeCandidates: planePhotos(located))
    }

    private struct Fix {
        let asset: Asset
        let point: GeoPoint
        var time: Date { asset.fileCreatedAt }
    }

    private static func usualPlaces(_ fixes: [Fix]) -> Set<String> {
        var cells: [TripCell: [Int]] = [:]
        var centers: [GeoPoint] = []
        var visits: [[Asset]] = []
        var known: [GeoPoint: Int] = [:]
        var previous: Int?
        for fix in fixes {
            // Centers are over 25 km apart. Within half that radius the closest
            // center is certain, which avoids grid searches for nearby shots.
            if let previous, centers[previous].distanceKm(to: fix.point) <= 12.5 {
                visits[previous].append(fix.asset)
                continue
            }
            if let index = known[fix.point] {
                previous = index
                visits[index].append(fix.asset)
                continue
            }
            let cell = TripCell(fix.point, width: 25)
            var closest: Int?
            var distance = 25.0
            _ = cell.nearby { neighbor in
                for index in cells[neighbor] ?? [] {
                    let km = centers[index].distanceKm(to: fix.point)
                    if km <= distance { closest = index; distance = km }
                }
                return false
            }
            let index = closest ?? centers.count
            if closest == nil {
                centers.append(fix.point)
                visits.append([])
                cells[cell, default: []].append(index)
            }
            previous = index
            known[fix.point] = index
            visits[index].append(fix.asset)
        }
        var usual = Set<String>()
        for visit in visits where visit.count >= 7 {
            let ordered = visit.sorted { $0.localDate < $1.localDate }
            // Record both ends of each occupied week. The shortest interval covering
            // seven weeks runs from the last visit in the first to the first in the seventh.
            var weeks: [(first: Date, last: Date)] = []
            var weekEnd = Date.distantPast
            for photo in ordered {
                let date = photo.localDate
                if date >= weekEnd {
                    weekEnd = LocalClock.calendar.dateInterval(of: .weekOfYear, for: date)!.end
                    weeks.append((date, date))
                } else {
                    weeks[weeks.count - 1].last = date
                }
            }
            guard weeks.count >= 7 else { continue }
            var ranges: [ClosedRange<Date>] = []
            for i in 6..<weeks.count {
                let first = LocalClock.startOfDay(weeks[i - 6].last)
                let last = LocalClock.startOfDay(weeks[i].first)
                let end = LocalClock.calendar.date(byAdding: .year, value: 1, to: first)!
                guard last < end else { continue }
                let start = LocalClock.calendar.date(byAdding: .year, value: -1, to: last)!.addingTimeInterval(86400)
                let range = start...end.addingTimeInterval(-1)
                if let prior = ranges.last, prior.upperBound >= start {
                    ranges[ranges.count - 1] = prior.lowerBound...max(prior.upperBound, range.upperBound)
                } else {
                    ranges.append(range)
                }
            }
            var i = 0
            for photo in ordered {
                while i < ranges.count && ranges[i].upperBound < photo.localDate { i += 1 }
                if i < ranges.count && ranges[i].contains(photo.localDate) { usual.insert(photo.id) }
            }
        }
        return usual
    }

    private static func planePhotos(_ fixes: [Fix]) -> Set<String> {
        guard fixes.count > 1 else { return [] }
        func fast(_ a: Fix, _ b: Fix, minimum: Double) -> Bool {
            let distance = a.point.distanceKm(to: b.point)
            return distance >= minimum && distance * 3600 > 250 * b.time.timeIntervalSince(a.time)
        }
        var candidates: [Int] = []
        var start = 0
        while start < fixes.count {
            var end = start
            var moving = false
            while end + 1 < fixes.count && fixes[end + 1].time.timeIntervalSince(fixes[end].time) <= 600 {
                moving =
                    moving || fast(fixes[end], fixes[end + 1], minimum: 3)
                    || fast(fixes[start], fixes[end + 1], minimum: 3)
                end += 1
            }
            if moving || (start > 0 && fast(fixes[start - 1], fixes[start], minimum: 20))
                || (end + 1 < fixes.count && fast(fixes[end], fixes[end + 1], minimum: 20))
            {
                candidates.append(contentsOf: start...end)
            }
            start = end + 1
        }
        guard !candidates.isEmpty else { return [] }
        var cells: [TripCell: [Int]] = [:]
        for (i, fix) in fixes.enumerated() { cells[TripCell(fix.point, width: 5), default: []].append(i) }
        func hasNeighbor(_ indices: [Int], _ fix: Fix, from: Double, to: Double) -> Bool {
            let lower = fix.time.addingTimeInterval(from), upper = fix.time.addingTimeInterval(to)
            var low = 0, high = indices.count
            while low < high {
                let mid = (low + high) / 2
                if fixes[indices[mid]].time < lower { low = mid + 1 } else { high = mid }
            }
            for index in indices[low...] {
                let other = fixes[index]
                if other.time > upper { break }
                if other.point.distanceKm(to: fix.point) <= 5 { return true }
            }
            return false
        }
        var result = Set<String>()
        for i in candidates {
            let fix = fixes[i]
            let anchored = TripCell(fix.point, width: 5).nearby { cell in
                guard let indices = cells[cell] else { return false }
                return hasNeighbor(indices, fix, from: -43200, to: -600)
                    || hasNeighbor(indices, fix, from: 600, to: 43200)
            }
            if !anchored { result.insert(fix.asset.id) }
        }
        return result
    }

    static func planeIDs(in assets: [Asset], library: Library) -> Set<String> {
        let located = assets.filter { $0.coordinate != nil }
        let ids = Set(located.lazy.map(\.id).filter(library.planeCandidates.contains))
        return ids.count == located.count ? [] : ids
    }

    static func boundaryFiltered(_ assets: [Asset], start: Int, end: Int, library: Library) -> [Asset] {
        guard assets.contains(where: { $0.coordinate != nil && !library.usual.contains($0.id) }) else { return assets }
        return assets.filter {
            guard library.usual.contains($0.id) else { return true }
            let day = LocalClock.dayKey($0.localDate)
            return day != start && day != end
        }
    }

    @concurrent static func suggestions(in library: Library, saved: [SavedTrip] = [], states: PlaceStates.Table = [:])
        async -> [Suggestion]
    {
        var result: [Suggestion] = []
        var stretch: [Asset] = []
        var start: Int?, end: Int?
        var previousLocated: Date?
        let savedByStart = saved.sorted { $0.startDay < $1.startDay }
        var savedIndex = 0, latestSavedEnd = 0

        func finish() {
            defer { start = nil; end = nil; stretch.removeAll(keepingCapacity: true) }
            guard let start, let end else { return }
            while savedIndex < savedByStart.count && savedByStart[savedIndex].startDay <= end {
                latestSavedEnd = max(latestSavedEnd, savedByStart[savedIndex].endDay)
                savedIndex += 1
            }
            guard latestSavedEnd < start,
                LocalClock.daysBetween(LocalClock.dateFromDayKey(start), LocalClock.dateFromDayKey(end)) < 60
            else { return }
            let inside = stretch.filter { LocalClock.dayKey($0.localDate) <= end }
            let assets = boundaryFiltered(inside, start: start, end: end, library: library)
            guard start != end || assets.count >= 10 else { return }
            let plane = planeIDs(in: assets, library: library)
            let ground = assets.filter { !plane.contains($0.id) && $0.coordinate != nil }.sorted(by: chronological)
            let parts = parts(of: ground, states: states)
            result.append(
                Suggestion(
                    startDay: start, endDay: end, name: name(parts), parts: parts,
                    count: assets.count, cover: TripStory.cover(of: ground)))
        }

        for day in library.byDay.keys.sorted() {
            guard let assets = library.byDay[day] else { continue }
            let date = LocalClock.dateFromDayKey(day)
            if let previousLocated, date.timeIntervalSince(previousLocated) > 6 * 86400 { finish() }
            let located = assets.filter { $0.coordinate != nil }
            if located.isEmpty {
                if start != nil { stretch += assets }
                continue
            }
            previousLocated = date
            let usual = located.count { library.usual.contains($0.id) }
            if usual * 2 > located.count { finish(); continue }
            if start == nil && usual * 2 < located.count { start = day }
            if start != nil { stretch += assets; end = day }
        }
        finish()
        return result.reversed()
    }

    /// Bound a group of locations by its distance from a representative. Disjoint
    /// groups can be skipped together, including two busy cities just over 1,000 km apart.
    private indirect enum Cluster {
        case points([GeoPoint])
        case branch(center: GeoPoint, radius: Double, left: Cluster, right: Cluster)

        init(_ points: [GeoPoint]) {
            guard points.count > 24 else { self = .points(points); return }
            let center = points[0]
            let ordered = points.map { ($0, center.distanceKm(to: $0)) }.sorted { $0.1 < $1.1 }
            let mid = ordered.count / 2
            self = .branch(
                center: center, radius: ordered.last!.1,
                left: Cluster(ordered[..<mid].map(\.0)), right: Cluster(ordered[mid...].map(\.0)))
        }

        func connects(to point: GeoPoint) -> Bool {
            switch self {
            case .points(let points):
                return points.contains { point.distanceKm(to: $0) <= 1000 }
            case let .branch(center, radius, left, right):
                let distance = point.distanceKm(to: center)
                if distance <= 1000 { return true }
                guard distance - radius <= 1000 else { return false }
                return left.connects(to: point) || right.connects(to: point)
            }
        }
    }

    /// Ground photos in capture order. A 500 km cube's diagonal is under 1,000 km
    /// on Earth, so all photos in a cube already belong to one connected component.
    static func parts(of ground: [Asset], states: PlaceStates.Table) -> [Part] {
        var points: [TripCell: Set<GeoPoint>] = [:]
        for asset in ground {
            guard let point = Spells.geoPoint(asset) else { continue }
            points[TripCell(point, width: 500), default: []].insert(point)
        }
        var clusters: [TripCell: Cluster] = [:]
        var component: [TripCell: Int] = [:]
        var count = 0
        for cell in points.keys where component[cell] == nil {
            var queue = [cell]
            component[cell] = count
            while let current = queue.popLast() {
                for x in -2...2 {
                    for y in -2...2 {
                        for z in -2...2 {
                            var neighbor = current
                            neighbor.x += x
                            neighbor.y += y
                            neighbor.z += z
                            guard component[neighbor] == nil, let other = points[neighbor] else { continue }
                            let cluster = clusters[neighbor] ?? Cluster(Array(other))
                            clusters[neighbor] = cluster
                            guard points[current]!.contains(where: cluster.connects) else { continue }
                            component[neighbor] = count
                            queue.append(neighbor)
                        }
                    }
                }
            }
            count += 1
        }
        var groups = Array(repeating: [Asset](), count: count)
        for asset in ground {
            if let point = Spells.geoPoint(asset), let i = component[TripCell(point, width: 500)] {
                groups[i].append(asset)
            }
        }
        func span(_ assets: [Asset]) -> TimeInterval {
            assets.last!.fileCreatedAt.timeIntervalSince(assets.first!.fileCreatedAt)
        }
        let longest = groups.map(span).max() ?? 0
        return groups.sorted { chronological($0[0], $1[0]) }.map { assets in
            func ranked(_ values: [String]) -> [(key: String, value: Int)] {
                var counts: [String: Int] = [:]
                for value in values where !value.isEmpty { counts[value, default: 0] += 1 }
                return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            }
            let cities = ranked(assets.compactMap(\.city))
            let regions = ranked(assets.compactMap { TripCity($0).flatMap { states[$0] } })
            let countries = ranked(assets.compactMap(\.country)).map(\.key)
            let winner = [cities.first, regions.first].compactMap { $0 }.first { $0.value * 5 >= assets.count * 3 }
            let name = winner?.key ?? countries.prefix(2).joined(separator: " & ")
            return Part(
                assets: assets, name: name.isEmpty ? "Trip" : name, countries: countries,
                onTheWay: span(assets) < 86400 && longest > 86400)
        }
    }

    static func name(_ parts: [Part]) -> String {
        let stops = parts.filter { !$0.onTheWay }
        var seen = Set<String>()
        let names = stops.map(\.name).filter { seen.insert($0).inserted }
        if names.count <= 3 { return names.isEmpty ? "Trip" : names.joined(separator: " & ") }
        seen.removeAll()
        return stops.flatMap(\.countries).filter { seen.insert($0).inserted }.prefix(3).joined(separator: " & ")
    }
}
