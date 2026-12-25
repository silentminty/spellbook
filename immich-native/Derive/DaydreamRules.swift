import Foundation

nonisolated enum DaydreamRules {
    static let start = 5 * 60
    static let partMinutes = (24 * 60 - start) / 12
    static let unavailable = SpellAvailability.unavailable("Needs 6 camera photos from 3 years")

    static func part(_ minute: Int) -> Int? {
        guard (start..<1440).contains(minute) else { return nil }
        return (minute - start) / partMinutes
    }

    static func eligible(_ photo: Asset) -> Bool {
        photo.isImage && !photo.isTrashed && !(photo.originalFileName.map(CameraPhotos.isWhatsAppName) ?? false)
    }

    struct Photo: Sendable {
        let asset: Asset
        let minute: Int
        let place: String?
        let year: Int

        init(_ asset: Asset, year: Int) {
            self.asset = asset
            self.year = year
            minute = LocalClock.minuteOfDay(asset.localDate)
            let city = asset.city?.trimmingCharacters(in: .whitespacesAndNewlines)
            let country = asset.country?.trimmingCharacters(in: .whitespacesAndNewlines)
            place = [city, country].compactMap { $0 }.first { !$0.isEmpty }?.lowercased()
        }

        func follows(_ previous: Photo) -> Bool {
            minute - previous.minute >= 40 && year != previous.year
                && (place == nil || previous.place == nil || place != previous.place)
        }
    }

    struct Library: Sendable {
        private(set) var parts = [[Photo]](repeating: [], count: 12)
        private var years: Set<Int> = []

        /// A nil ID set gives Home an upper bound before the camera list has been requested.
        init(_ assets: [Asset], cameraIDs: Set<String>? = nil, matching: Set<String>? = nil) {
            for day in LibraryOrder.days(assets) {
                let year = day.key / 10_000
                for asset in day.assets
                where (cameraIDs?.contains(asset.id) ?? true)
                    && (matching?.contains(asset.id) ?? true) && eligible(asset)
                {
                    let photo = Photo(asset, year: year)
                    guard let index = part(photo.minute) else { continue }
                    parts[index].append(photo)
                    years.insert(year)
                }
            }
        }

        func canMakeDay(minimum: Int) -> Bool {
            guard parts.count(where: { !$0.isEmpty }) >= minimum, years.count >= 2 else { return false }
            guard minimum < 6 || years.count >= 3 else { return false }
            var rng = SeededGenerator(seed: 1)
            return plan(minimum: minimum, recent: [], using: &rng).count >= minimum
        }

        /// A favorite at the end of a part can block the only choice in the next one. Try the
        /// ordinary draw first. Only a short draw needs to search for a different path.
        private func plan<G: RandomNumberGenerator>(
            minimum: Int, recent: Set<String>, using rng: inout G
        ) -> [Photo] {
            var day: [Photo] = []
            for group in parts {
                if let next = Self.pick(group, after: day, recent: recent, using: &rng) { day.append(next) }
            }
            if day.count >= minimum && (minimum < 6 || Set(day.map(\.year)).count >= 3) { return day }

            // Only the minute, year and place decide what can follow, and for one year and place the
            // earliest minute leaves the most room. That keeps the search small in a large library.
            let choices = parts.map { group in
                var seen: Set<Slot> = []
                return group.filter { seen.insert(Slot($0)).inserted }.sorted { $0.minute < $1.minute }
            }
            var failed: Set<Prefix> = []
            day.removeAll(keepingCapacity: true)
            func finish(_ index: Int) -> Bool {
                guard !Task.isCancelled else { return false }
                let used = Set(day.map(\.year))
                let enoughYears = minimum < 6 || used.count >= 3
                if day.count >= minimum && enoughYears { return true }
                guard index < parts.count, day.count + parts.count - index >= minimum else { return false }
                let prefix = Prefix(
                    index: index, count: day.count, minute: day.last?.minute, year: day.last?.year,
                    place: day.last?.place, years: enoughYears ? [] : used)
                guard failed.insert(prefix).inserted else { return false }
                let group = parts[index]
                let preferred = Self.pick(group, after: day, recent: recent, using: &rng)
                if let preferred {
                    day.append(preferred)
                    if finish(index + 1) { return true }
                    day.removeLast()
                }
                var tried: Set<Slot> = []
                for photo in choices[index] {
                    if let last = day.last, !photo.follows(last) { continue }
                    guard tried.insert(Slot(year: photo.year, place: photo.place)).inserted else { continue }
                    day.append(photo)
                    if finish(index + 1) { return true }
                    day.removeLast()
                }
                return finish(index + 1)
            }
            guard finish(0) else { return [] }
            guard let last = day.last, let end = part(last.minute) else { return day }
            for group in parts.dropFirst(end + 1) {
                if let next = Self.pick(group, after: day, recent: recent, using: &rng) { day.append(next) }
            }
            return day
        }

        private struct Slot: Hashable {
            var minute: Int?
            let year: Int
            let place: String?

            init(year: Int, place: String?) {
                self.year = year
                self.place = place
            }

            init(_ photo: Photo) {
                self.init(year: photo.year, place: photo.place)
                minute = photo.minute
            }
        }

        private struct Prefix: Hashable {
            let index: Int
            let count: Int
            let minute: Int?
            let year: Int?
            let place: String?
            let years: Set<Int>
        }

        func make<G: RandomNumberGenerator>(
            minimum: Int = 0, recent: Set<String>, using rng: inout G,
            isPaper: @Sendable (Asset) async throws -> Bool
        ) async throws -> [Asset] {
            var planned = plan(minimum: minimum, recent: recent, using: &rng)
            // An early draw can spend the only year available in a later part.
            // Exchange it for an unused year if both of its neighbors still fit.
            if Set(planned.map(\.year)).count < min(planned.count, years.count) {
                for i in planned.indices {
                    let current = planned[i]
                    guard planned.count(where: { $0.year == current.year }) > 1,
                        let index = part(current.minute)
                    else { continue }
                    let used = Set(planned.map(\.year))
                    let alternatives = parts[index].filter { photo in
                        !used.contains(photo.year) && (i == 0 || photo.follows(planned[i - 1]))
                            && (i + 1 == planned.count || planned[i + 1].follows(photo))
                    }
                    if let replacement = Self.pick(alternatives, after: [], recent: recent, using: &rng) {
                        planned[i] = replacement
                    }
                }
            }
            var day: [Photo] = []
            var intact = true
            for (index, var group) in parts.enumerated() {
                let choice = planned.first { part($0.minute) == index }
                if intact && choice == nil { continue }
                for attempt in 0..<3 {
                    try Task.checkCancellation()
                    let pick = intact ? choice : Self.pick(group, after: day, recent: recent, using: &rng)
                    guard let next = pick else { break }
                    if try await !isPaper(next.asset) {
                        day.append(next)
                        break
                    }
                    intact = false
                    if attempt < 2 { group.removeAll { $0.asset.id == next.asset.id } }
                }
            }
            return day.map(\.asset)
        }

        /// Reservoir sampling keeps ties uniform without sorting a library-sized array.
        private static func pick<G: RandomNumberGenerator>(
            _ group: [Photo], after day: [Photo], recent: Set<String>, using rng: inout G
        ) -> Photo? {
            let used = Set(day.map(\.year))
            var best: Photo?
            var rank = Int.max
            var ties = 0
            for photo in group {
                if let last = day.last, !photo.follows(last) { continue }
                let priority =
                    (used.contains(photo.year) ? 4 : 0)
                    + (recent.contains(photo.asset.id) ? 2 : 0) + (photo.asset.isFavorite ? 0 : 1)
                guard priority <= rank else { continue }
                if priority < rank {
                    rank = priority
                    ties = 0
                }
                ties += 1
                if ties == 1 || Int.random(in: 0..<ties, using: &rng) == 0 { best = photo }
            }
            return best
        }
    }

    static func availability(of assets: [Asset]) -> SpellAvailability {
        Library(assets).canMakeDay(minimum: 6) ? .available : unavailable
    }

    static func qualifies(_ day: [Asset]) -> Bool {
        day.count >= 6 && Set(day.map { LocalClock.year($0.localDate) }).count >= 3
    }

    /// Device time sets the daily reset. Capture times above use each photo's wall clock.
    static func dayStart(_ now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let hour = calendar.component(.hour, from: now)
        let date = hour < 5 ? calendar.date(byAdding: .day, value: -1, to: today) ?? today : today
        return calendar.date(bySettingHour: 5, minute: 0, second: 0, of: date) ?? date
    }

    static func closestIndex(in day: [Asset], at now: Date, calendar: Calendar = .current) -> Int? {
        guard !day.isEmpty else { return nil }
        if calendar.component(.hour, from: now) < 5 { return day.indices.last }
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        return day.indices.last { index in
            guard index > 0 else { return true }
            return minute * 2 >= LocalClock.minuteOfDay(day[index - 1].localDate)
                + LocalClock.minuteOfDay(day[index].localDate)
        }
    }

    static func nextChange(in day: [Asset], after now: Date, calendar: Calendar = .current) -> Date? {
        guard !day.isEmpty else { return nil }
        let reset = calendar.date(byAdding: .day, value: 1, to: dayStart(now, calendar: calendar))
        guard let index = closestIndex(in: day, at: now, calendar: calendar), index + 1 < day.count else {
            return reset
        }
        let minute =
            (LocalClock.minuteOfDay(day[index].localDate) + LocalClock.minuteOfDay(day[index + 1].localDate) + 1) / 2
        return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: now)
    }
}
