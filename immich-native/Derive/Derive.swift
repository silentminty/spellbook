import Foundation
import CoreLocation

// Derived logic computed on the client (spec §8).

nonisolated struct GeoPoint: Codable, Hashable, Sendable {
    var lat: Double
    var lon: Double

    func distanceKm(to o: GeoPoint) -> Double {
        let r = 6371.0
        let dLat = (o.lat - lat) * .pi / 180, dLon = (o.lon - lon) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat * .pi / 180) * cos(o.lat * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }

    /// Initial bearing in degrees (0 = north).
    func bearing(to o: GeoPoint) -> Double {
        let φ1 = lat * .pi / 180, φ2 = o.lat * .pi / 180, Δλ = (o.lon - lon) * .pi / 180
        let y = sin(Δλ) * cos(φ2)
        let x = cos(φ1) * sin(φ2) - sin(φ1) * cos(φ2) * cos(Δλ)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

// MARK: Home location

nonisolated enum HomeLocator {
    /// The most frequent ~1 km grid cell among assets taken 20:00–08:00 local
    /// time over the last 2 years.
    static func detect(_ assets: [Asset], now: Date = Date()) -> GeoPoint? {
        candidates(assets, now: now, limit: 1).first?.point
    }

    struct Candidate: Hashable, Sendable { let point: GeoPoint; let count: Int }

    static func candidates(_ assets: [Asset], now: Date = Date(), limit: Int = 5) -> [Candidate] {
        let cutoff = now.addingTimeInterval(-2 * 365 * 86400)
        var cells: [Int64: (lat: Double, lon: Double, n: Int)] = [:]
        for a in assets {
            guard a.fileCreatedAt >= cutoff, let lat = a.latitude, let lon = a.longitude, lat != 0 || lon != 0 else { continue }
            let h = LocalClock.hour(a.localDate)
            guard h >= 20 || h < 8 else { continue }
            let key = cellKey(lat: lat, lon: lon)
            var c = cells[key] ?? (0, 0, 0)
            c.lat += lat; c.lon += lon; c.n += 1
            cells[key] = c
        }
        return cells.values.sorted { $0.n > $1.n }.prefix(limit).map {
            Candidate(point: GeoPoint(lat: $0.lat / Double($0.n), lon: $0.lon / Double($0.n)), count: $0.n)
        }
    }

    /// ~1 km cells (0.009° latitude; longitude scaled by latitude).
    static func cellKey(lat: Double, lon: Double, km: Double = 1) -> Int64 {
        let dLat = km / 111.0
        let dLon = km / max(1, 111.0 * cos(lat * .pi / 180))
        return Int64((lat / dLat).rounded(.down)) * 1_000_000 + Int64((lon / dLon).rounded(.down))
    }
}

// MARK: Trips

nonisolated struct Trip: Identifiable, Hashable, Sendable, Codable {
    var id: String { "\(startDay)-\(endDay)" }
    let startDay: Int     // yyyymmdd local
    let endDay: Int
    let name: String
    let country: String?
    let assetIDs: [String]
    let center: GeoPoint
    let distanceKm: Double

    var start: Date { LocalClock.dateFromDayKey(startDay) }
    var end: Date { LocalClock.dateFromDayKey(endDay) }
    var days: Int { (LocalClock.calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1 }
    var year: Int { startDay / 10000 }

    /// "Mon d–d, yyyy · N days"
    var label: String {
        let cal = LocalClock.calendar
        let s = cal.dateComponents([.year, .month, .day], from: start)
        let e = cal.dateComponents([.year, .month, .day], from: end)
        let sm = LocalClock.string(start, .dayMonth)
        let range: String
        if s.year != e.year {
            range = "\(LocalClock.string(start, .dayMonthYear)) – \(LocalClock.string(end, .dayMonthYear))"
        } else if s.month == e.month {
            range = s.day == e.day ? "\(sm), \(s.year ?? 0)" : "\(sm)–\(e.day ?? 0), \(s.year ?? 0)"
        } else {
            range = "\(sm) – \(LocalClock.string(end, .dayMonth)), \(s.year ?? 0)"
        }
        return "\(range) · \(days) day\(days == 1 ? "" : "s")"
    }
}

nonisolated enum TripDetector {
    /// Runs of consecutive local days where most geotagged assets are > 50 km
    /// from home; gaps of ≤ 1 day merge. Named after the most common country,
    /// or the most common city when the whole trip is in one country.
    static func detect(_ assets: [Asset], home: GeoPoint?, thresholdKm: Double = 50) -> [Trip] {
        guard let home else { return [] }
        struct Day { var away = 0; var total = 0; var ids: [String] = []; var cities: [String: Int] = [:]; var countries: [String: Int] = [:]; var lat = 0.0; var lon = 0.0; var maxKm = 0.0 }
        var days: [Int: Day] = [:]
        for a in assets {
            guard let lat = a.latitude, let lon = a.longitude, lat != 0 || lon != 0 else { continue }
            let key = LocalClock.dayKey(a.localDate)
            var d = days[key] ?? Day()
            d.total += 1
            let km = home.distanceKm(to: GeoPoint(lat: lat, lon: lon))
            if km > thresholdKm {
                d.away += 1
                d.ids.append(a.id)
                d.lat += lat; d.lon += lon
                d.maxKm = max(d.maxKm, km)
                if let c = a.city { d.cities[c, default: 0] += 1 }
                if let c = a.country { d.countries[c, default: 0] += 1 }
            }
            days[key] = d
        }
        let awayDays = days.filter { $0.value.away * 2 > $0.value.total }.keys.sorted()
        guard !awayDays.isEmpty else { return [] }

        var runs: [[Int]] = []
        var current: [Int] = [awayDays[0]]
        for k in awayDays.dropFirst() {
            let prev = LocalClock.dateFromDayKey(current.last!)
            let gap = LocalClock.calendar.dateComponents([.day], from: prev, to: LocalClock.dateFromDayKey(k)).day ?? 99
            if gap <= 2 { current.append(k) } else { runs.append(current); current = [k] }   // gap of ≤1 empty day merges
        }
        runs.append(current)

        return runs.compactMap { run -> Trip? in
            var cities: [String: Int] = [:], countries: [String: Int] = [:]
            var ids: [String] = []
            var lat = 0.0, lon = 0.0, n = 0.0, maxKm = 0.0
            for k in run {
                guard let d = days[k] else { continue }
                ids.append(contentsOf: d.ids)
                d.cities.forEach { cities[$0.key, default: 0] += $0.value }
                d.countries.forEach { countries[$0.key, default: 0] += $0.value }
                lat += d.lat; lon += d.lon; n += Double(d.away)
                maxKm = max(maxKm, d.maxKm)
            }
            guard n > 0 else { return nil }
            let topCountry = countries.max { $0.value < $1.value }?.key
            let topCity = cities.max { $0.value < $1.value }?.key
            let name = (countries.count <= 1 ? topCity : topCountry) ?? topCountry ?? "Trip"
            return Trip(startDay: run.first!, endDay: run.last!, name: name, country: topCountry, assetIDs: ids,
                        center: GeoPoint(lat: lat / n, lon: lon / n), distanceKm: maxKm)
        }
    }
}

// MARK: Ages

nonisolated enum AgeCalculator {
    /// Age at `localDate` from a "yyyy-MM-dd" birth date: years, or months when under 2.
    static func label(birthDate: String?, at localDate: Date) -> String? {
        guard let birthDate, let b = ImmichCoding.parseDay(birthDate), localDate >= b else { return nil }
        let c = LocalClock.calendar.dateComponents([.year, .month], from: b, to: localDate)
        let years = c.year ?? 0, months = c.month ?? 0
        if years < 2 {
            let total = years * 12 + months
            return total == 1 ? "1 mo" : "\(total) mos"
        }
        return years == 1 ? "1 yr" : "\(years) yrs"
    }
}

// MARK: Gap bands (missing-weekend strip)

nonisolated enum GapBands {
    static let thresholdHours = 6.0

    /// width = min(150, 24 + 30·log2(gapHours / 6)) pt when the gap exceeds 6 h; else 0.
    static func width(gapHours: Double) -> Double {
        guard gapHours > thresholdHours else { return 0 }
        return min(150, 24 + 30 * log2(gapHours / thresholdHours))
    }

    /// "Fri → Mon · 3 days" / "14:00 → 23:10 · 9 h"
    static func label(from a: Date, to b: Date) -> String {
        let hours = abs(b.timeIntervalSince(a)) / 3600
        let days = LocalClock.calendar.dateComponents([.day], from: LocalClock.startOfDay(min(a, b)), to: LocalClock.startOfDay(max(a, b))).day ?? 0
        if days == 0 {
            return "\(LocalClock.clock(min(a, b))) → \(LocalClock.clock(max(a, b))) · \(Int(hours.rounded())) h"
        }
        let older = min(a, b), newer = max(a, b)
        if days < 7 {
            return "\(LocalClock.string(older, .weekdayShort)) → \(LocalClock.string(newer, .weekdayShort)) · \(days) day\(days == 1 ? "" : "s")"
        }
        if days < 60 {
            return "\(LocalClock.string(older, .dayMonth)) → \(LocalClock.string(newer, .dayMonth)) · \(days) days"
        }
        let months = days / 30
        if months < 24 {
            return "\(LocalClock.string(older, .monthYear)) → \(LocalClock.string(newer, .monthYear)) · \(months) months"
        }
        return "\(LocalClock.year(older)) → \(LocalClock.year(newer)) · \(days / 365) years"
    }
}
