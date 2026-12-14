import Foundation

// Rules for the Home "spells": small cards that each do one thing with the
// library. Everything here is pure: callers pass plain inputs (assets that are
// already loaded, a count of named people, the last trip, today's wall-clock
// date) and get plain values back. No networking, no UI.
//
// All dates are wall-clock times (see `LocalClock`): an asset's month/day/year is
// the one the photographer saw, never the device's time zone.

nonisolated enum SpellID: String, CaseIterable, Codable, Hashable, Sendable {
    case yearsAgoToday = "years-ago-today"
    case colourOfYear = "colour-of-year"
    case livePortraits = "live-portraits"
    case peopleOverTime = "people-over-time"
    case lastTrip = "last-trip"
    case spin = "spin"
    case play = "play"

    /// The order spells appear in until the user rearranges them.
    static let defaultOrder: [SpellID] = [.yearsAgoToday, .colourOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play]

    var title: String {
        switch self {
        case .yearsAgoToday: "Years ago today"
        case .colourOfYear: "Colour of your year"
        case .livePortraits: "Live portraits"
        case .peopleOverTime: "People over time"
        case .lastTrip: "Last trip"
        case .spin: "Spin"
        case .play: "Play your library"
        }
    }
}

nonisolated struct SpellAvailability: Hashable, Sendable {
    let isAvailable: Bool
    /// Why the spell can't show yet; nil when it is available.
    let reason: String?

    static let available = SpellAvailability(isAvailable: true, reason: nil)
    static func unavailable(_ reason: String) -> SpellAvailability { SpellAvailability(isAvailable: false, reason: reason) }
}

nonisolated enum Spells {
    /// Spin needs at least this many assets to feel random.
    static let spinMinimumAssets = 20
    static let livePortraitsLimit = 4

    // MARK: Availability

    static func availability(
        _ spell: SpellID,
        assets: [Asset],
        namedPeopleCount: Int,
        lastTrip: Trip?,
        today: Date
    ) -> SpellAvailability {
        switch spell {
        case .yearsAgoToday:
            return yearsAgoToday(assets, today: today).isEmpty
                ? .unavailable("Needs photos from this day in an earlier year") : .available
        case .colourOfYear:
            return colourOfYear(assets, today: today).contains { !$0.assets.isEmpty }
                ? .available : .unavailable("Needs photos from this year")
        case .livePortraits:
            return assets.contains { $0.isLivePhoto && !$0.isTrashed }
                ? .available : .unavailable("Needs Live Photos")
        case .peopleOverTime:
            return namedPeopleCount > 0 ? .available : .unavailable("Needs named people")
        case .lastTrip:
            return lastTrip != nil ? .available : .unavailable("Needs photos with locations away from home")
        case .spin:
            let n = assets.reduce(0) { $0 + ($1.isTrashed ? 0 : 1) }
            return n >= spinMinimumAssets ? .available : .unavailable("Needs at least \(spinMinimumAssets) photos")
        case .play:
            return assets.contains { !$0.isTrashed && ($0.isVideo || $0.isLivePhoto) }
                ? .available : .unavailable("Needs videos or Live Photos")
        }
    }

    /// Availability of every spell, in `SpellID.defaultOrder`.
    static func availability(
        assets: [Asset], namedPeopleCount: Int, lastTrip: Trip?, today: Date
    ) -> [SpellID: SpellAvailability] {
        Dictionary(uniqueKeysWithValues: SpellID.allCases.map {
            ($0, availability($0, assets: assets, namedPeopleCount: namedPeopleCount, lastTrip: lastTrip, today: today))
        })
    }

    // MARK: Years ago today

    struct YearGroup: Hashable, Sendable {
        let year: Int
        /// Newest first.
        let assets: [Asset]
    }

    /// Assets taken on `today`'s month and day (wall clock) in an earlier year,
    /// grouped by year, newest year first. Empty when there are none.
    static func yearsAgoToday(_ assets: [Asset], today: Date) -> [YearGroup] {
        let cal = LocalClock.calendar
        let t = cal.dateComponents([.year, .month, .day], from: today)
        var byYear: [Int: [Asset]] = [:]
        for a in assets where !a.isTrashed {
            let c = cal.dateComponents([.year, .month, .day], from: a.localDate)
            guard c.month == t.month, c.day == t.day, let y = c.year, y < (t.year ?? 0) else { continue }
            byYear[y, default: []].append(a)
        }
        return byYear.keys.sorted(by: >).map { YearGroup(year: $0, assets: newestFirst(byYear[$0] ?? [])) }
    }

    // MARK: Colour of your year

    struct MonthGroup: Hashable, Sendable {
        /// 1...12
        let month: Int
        /// Newest first; empty for months with no photos.
        let assets: [Asset]
    }

    /// Always 12 groups (January to December) for `today`'s year by wall clock.
    static func colourOfYear(_ assets: [Asset], today: Date) -> [MonthGroup] {
        let cal = LocalClock.calendar
        let year = cal.component(.year, from: today)
        var byMonth: [Int: [Asset]] = [:]
        for a in assets where !a.isTrashed {
            let c = cal.dateComponents([.year, .month], from: a.localDate)
            guard c.year == year, let m = c.month else { continue }
            byMonth[m, default: []].append(a)
        }
        return (1...12).map { MonthGroup(month: $0, assets: newestFirst(byMonth[$0] ?? [])) }
    }

    // MARK: Spin

    struct SpinDay: Hashable, Sendable {
        /// yyyymmdd, wall clock (see `LocalClock.dayKey`).
        let dayKey: Int
        /// Newest first; never empty.
        let assets: [Asset]
        var date: Date { LocalClock.dateFromDayKey(dayKey) }
    }

    /// A random day that has photos, or nil when the library is too small.
    /// Pass a seeded generator (`SeededGenerator`) for repeatable results.
    static func spinDay<G: RandomNumberGenerator>(_ assets: [Asset], using rng: inout G) -> SpinDay? {
        let live = assets.filter { !$0.isTrashed }
        guard live.count >= spinMinimumAssets else { return nil }
        let days = Dictionary(grouping: live) { LocalClock.dayKey($0.localDate) }
        guard let key = days.keys.sorted().randomElement(using: &rng), let list = days[key] else { return nil }
        return SpinDay(dayKey: key, assets: newestFirst(list))
    }

    static func spinDay(_ assets: [Asset]) -> SpinDay? {
        var rng = SystemRandomNumberGenerator()
        return spinDay(assets, using: &rng)
    }

    // MARK: Live portraits

    /// The newest Live Photos, up to `limit`, newest first.
    static func livePortraits(_ assets: [Asset], limit: Int = livePortraitsLimit) -> [Asset] {
        Array(newestFirst(assets.filter { $0.isLivePhoto && !$0.isTrashed }).prefix(max(0, limit)))
    }

    // MARK: Helpers

    /// Newest capture first; ties broken by id so the order is stable.
    private static func newestFirst(_ assets: [Asset]) -> [Asset] {
        assets.sorted { $0.fileCreatedAt != $1.fileCreatedAt ? $0.fileCreatedAt > $1.fileCreatedAt : $0.id < $1.id }
    }
}

/// A small deterministic generator (SplitMix64) so random picks can be tested.
nonisolated struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: Preferences

/// Where `SpellPreferences` keeps its values. `UserDefaults` conforms; tests pass an in-memory store.
nonisolated protocol SpellPreferenceStore {
    func stringArray(forKey key: String) -> [String]?
    func set(_ value: [String], forKey key: String)
}

extension UserDefaults: SpellPreferenceStore {
    nonisolated func set(_ value: [String], forKey key: String) { set(value as Any?, forKey: key) }
}

/// The user's spell order and hidden spells, stored on the device (not per server).
nonisolated struct SpellPreferences {
    static let orderKey = "spells.order"
    static let hiddenKey = "spells.hidden"

    private let store: SpellPreferenceStore

    init(store: SpellPreferenceStore = UserDefaults.standard) { self.store = store }

    /// The saved order with unknown ids dropped and spells added since it was saved
    /// appended in default order. Without a saved order: the default order.
    var order: [SpellID] {
        var result: [SpellID] = []
        for raw in store.stringArray(forKey: Self.orderKey) ?? [] {
            if let id = SpellID(rawValue: raw), !result.contains(id) { result.append(id) }
        }
        for id in SpellID.defaultOrder where !result.contains(id) { result.append(id) }
        return result
    }

    var hidden: Set<SpellID> {
        Set((store.stringArray(forKey: Self.hiddenKey) ?? []).compactMap(SpellID.init(rawValue:)))
    }

    func setOrder(_ order: [SpellID]) {
        store.set(order.map(\.rawValue), forKey: Self.orderKey)
    }

    func setHidden(_ spell: SpellID, _ isHidden: Bool) {
        var h = hidden
        if isHidden { h.insert(spell) } else { h.remove(spell) }
        store.set(SpellID.defaultOrder.filter(h.contains).map(\.rawValue), forKey: Self.hiddenKey)
    }

    /// Moves `spell` by `offset` places (negative = earlier), clamped to the ends.
    func move(_ spell: SpellID, by offset: Int) {
        var o = order
        guard let i = o.firstIndex(of: spell) else { return }
        let j = min(max(i + offset, 0), o.count - 1)
        o.remove(at: i)
        o.insert(spell, at: j)
        setOrder(o)
    }

    /// Spells to show, in order: not hidden and available.
    func visible(available: (SpellID) -> Bool) -> [SpellID] {
        let h = hidden
        return order.filter { !h.contains($0) && available($0) }
    }
}
