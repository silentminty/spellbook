import Foundation
import CoreGraphics

// Rules for the Home "spells": small cards that each do one thing with the
// library. Everything here is pure: callers pass plain inputs (assets that are
// already loaded, a count of named people, the last trip, today's wall-clock
// date) and get plain values back. No networking, no UI.
//
// All dates are wall-clock times (see `LocalClock`): an asset's month/day/year is
// the one the photographer saw, never the device's time zone.

nonisolated enum SpellID: String, CaseIterable, Codable, Hashable, Sendable {
    case yearsAgoToday = "years-ago-today"
    case colorOfYear = "color-of-year"
    case livePortraits = "live-portraits"
    case peopleOverTime = "people-over-time"
    case lastTrip = "last-trip"
    case spin = "spin"
    case play = "play"
    /// By heart. The raw value is still "silver", its name before the redesign, so saved arrangements keep their place.
    case silver = "silver"
    /// Atlas keeps its former raw value so saved and synced arrangements keep their place.
    case passport = "passport"
    /// Daydream keeps its original ID for saved arrangements.
    case impossibleDay = "impossible-day"
    case wideWorld = "wide-world"
    // Stand-in spells: always available, with placeholder art.
    case goldenHour = "golden-hour"
    case whereItBegan = "where-it-began"

    /// The order spells appear in until the user rearranges them.
    static let defaultOrder: [SpellID] = [
        .yearsAgoToday, .colorOfYear, .livePortraits, .peopleOverTime, .lastTrip, .spin, .play,
        .silver, .passport, .impossibleDay, .wideWorld, .goldenHour, .whereItBegan,
    ]

    /// Spells put away for now: not on Home, and not in the tray of spells to add. Saved arrangements keep their places,
    /// so taking one out of this set brings it back where it was. While Echoes (`play`) is in it, the app also
    /// downloads no recordings to listen to, and Settings leaves Echoes out.
    static let shelved: Set<SpellID> = [.play, .goldenHour, .whereItBegan]

    /// `defaultOrder` without the shelved spells.
    static let activeOrder: [SpellID] = defaultOrder.filter { !shelved.contains($0) }

    var title: String {
        switch self {
        case .yearsAgoToday: "Years ago today"
        case .colorOfYear: "Palette"
        case .livePortraits: "Live portraits"
        case .peopleOverTime: "People over time"
        case .lastTrip: "Trips"
        case .spin: "Spin"
        case .play: "Echoes"
        case .silver: "By heart"
        case .passport: "Atlas"
        case .impossibleDay: "Daydream"
        case .wideWorld: "Wide world"
        case .goldenHour: "Golden hour"
        case .whereItBegan: "Where it began"
        }
    }
}

nonisolated struct SpellAvailability: Hashable, Sendable {
    let isAvailable: Bool
    /// Why the spell can't show yet; nil when it is available.
    let reason: String?

    static let available = SpellAvailability(isAvailable: true, reason: nil)
    static func unavailable(_ reason: String) -> SpellAvailability {
        SpellAvailability(isAvailable: false, reason: reason)
    }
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
        today: Date
    ) -> SpellAvailability {
        switch spell {
        case .yearsAgoToday:
            return yearsAgoToday(assets, today: today).isEmpty
                ? .unavailable("Needs photos from this day in an earlier year") : .available
        case .colorOfYear:
            let year = LocalClock.year(today)
            return assets.contains { !$0.isTrashed && LocalClock.year($0.localDate) == year }
                ? .available : .unavailable("Needs a photo from this year")
        case .livePortraits:
            return assets.contains(where: isLivePortrait)
                ? .available : .unavailable("Needs Live Photos")
        case .peopleOverTime:
            return namedPeopleCount > 0 ? .available : .unavailable("Needs named people")
        case .lastTrip:
            return assets.contains { !$0.isTrashed } ? .available : .unavailable("Needs a photo")
        case .spin:
            let n = assets.reduce(0) { $0 + ($1.isTrashed ? 0 : 1) }
            return n >= spinMinimumAssets ? .available : .unavailable("Needs at least \(spinMinimumAssets) photos")
        case .play:
            return echoesAvailability(soundCount: 0)
        case .silver:
            return ByHeart.availability(count: assets.reduce(0) { $0 + ($1.isFavorite && !$1.isTrashed ? 1 : 0) })
        case .passport:
            return Atlas.availability(assets: assets)
        case .impossibleDay:
            return DaydreamRules.availability(of: assets)
        case .wideWorld:
            // Home has no camera list, so only 360° photos count until `WideWorldStore` answers.
            return WideWorldRules.places(WideWorldRules.candidates(in: assets), cameraIDs: nil).isEmpty
                ? WideWorldRules.unavailable : .available
        case .goldenHour, .whereItBegan:
            return .available
        }
    }

    static func echoesAvailability(soundCount: Int) -> SpellAvailability {
        soundCount >= EchoesTuning.minimumSounds ? .available : .unavailable("Still listening for sounds")
    }

    /// Availability of every spell, in `SpellID.defaultOrder`.
    static func availability(
        assets: [Asset], namedPeopleCount: Int, today: Date
    ) -> [SpellID: SpellAvailability] {
        Dictionary(
            uniqueKeysWithValues: SpellID.allCases.map {
                ($0, availability($0, assets: assets, namedPeopleCount: namedPeopleCount, today: today))
            })
    }

    // MARK: Years ago today

    struct YearGroup: Hashable, Sendable {
        let year: Int
        /// Newest first.
        let assets: [Asset]
    }

    struct YearsAgoTodayPage: Hashable, Sendable {
        struct Section: Hashable, Sendable {
            let year: Int
            let yearsAgo: Int
            /// Oldest wall-clock capture first.
            let assets: [Asset]

            var subtitle: String { Spells.yearsAgoTodaySubtitle(yearsAgo) }
        }

        /// Newest year first.
        let sections: [Section]
        var assets: [Asset] { sections.flatMap(\.assets) }
        /// For the Viewer over the corridor: older years are to the left in both.
        var assetsOldestFirst: [Asset] { sections.reversed().flatMap(\.assets) }
    }

    static func yearsAgoTodaySubtitle(_ yearsAgo: Int) -> String {
        switch yearsAgo {
        case 0: "This year"
        case 1: "Last year"
        default: "\(yearsAgo) years ago"
        }
    }

    /// Matching years and captures, both newest first for Home.
    static func yearsAgoToday(_ assets: [Asset], today: Date) -> [YearGroup] {
        yearsAgoTodayMatches(assets, today: today).map { year, matches in
            YearGroup(year: year, assets: newestFirst(matches))
        }
    }

    /// `withThisYear` adds `today`'s own year, for a page that is about a date and not about today.
    static func yearsAgoTodayPage(_ assets: [Asset], today: Date, withThisYear: Bool = false) -> YearsAgoTodayPage {
        let currentYear = LocalClock.year(today)
        let sections = yearsAgoTodayMatches(assets, today: today, withThisYear: withThisYear).map { year, matches in
            YearsAgoTodayPage.Section(
                year: year, yearsAgo: currentYear - year,
                assets: matches.sorted {
                    let lhs = $0.localDate, rhs = $1.localDate
                    return lhs != rhs ? lhs < rhs : $0.id < $1.id
                })
        }
        return YearsAgoTodayPage(sections: sections)
    }

    /// Picks a cover from one year's matches. Within a priority, prefer the newest capture.
    static func yearsAgoTodayCover(_ assets: [Asset], peopleByAssetID: [String: [PersonDTO]]? = nil) -> Asset? {
        assets.lazy.filter { !$0.isTrashed }.map { asset in
            (asset: asset, priority: coverPriority(asset, people: peopleByAssetID?[asset.id] ?? []))
        }.min {
            $0.priority != $1.priority ? $0.priority > $1.priority : capturesNewestFirst($0.asset, $1.asset)
        }?.asset
    }

    private static func coverPriority(_ asset: Asset, people: [PersonDTO]) -> Int {
        if asset.isFavorite { return 3 }
        if people.contains(where: { !$0.name.isEmpty }) { return 2 }
        return people.isEmpty ? 0 : 1
    }

    struct YearsAgoTodayDay: Hashable, Sendable {
        let key: Int
        private let includesLeapDay: Bool
        private let includesThisYear: Bool

        init(today: Date, withThisYear: Bool = false) {
            key = LocalClock.dayKey(today)
            includesLeapDay = key % 10_000 == 228 && Self.daysInMonth(of: today) == 28
            includesThisYear = withThisYear
        }

        /// The day of this year, all of it, on which a photo from `photoDay` (a day key) comes back. One from
        /// February 29 comes back on the 28th when this year has no 29th.
        init(photoDay: Int, today: Date) {
            let year = LocalClock.year(today)
            var monthDay = photoDay % 10_000
            if monthDay == 229, Self.daysInMonth(of: LocalClock.date(year: year, month: 2)) == 28 { monthDay = 228 }
            self.init(today: LocalClock.dateFromDayKey(year * 10_000 + monthDay), withThisYear: true)
        }

        /// The months and days (mmdd) that `matches` accepts.
        var monthDays: [Int] { [key % 10_000] + (includesLeapDay ? [229] : []) }

        func matches(_ dayKey: Int) -> Bool {
            let year = dayKey / 10_000, thisYear = key / 10_000
            return (year < thisYear || (includesThisYear && year == thisYear)) && monthDays.contains(dayKey % 10_000)
        }

        private static func daysInMonth(of date: Date) -> Int? {
            LocalClock.calendar.range(of: .day, in: .month, for: date)?.count
        }
    }

    private static func yearsAgoTodayMatches(_ assets: [Asset], today: Date, withThisYear: Bool = false) -> [(
        Int, [Asset]
    )] {
        let day = YearsAgoTodayDay(today: today, withThisYear: withThisYear)
        var byYear: [Int: [Asset]] = [:]
        for photos in LibraryOrder.days(assets) where day.matches(photos.key) {
            let shown = photos.assets.filter { !$0.isTrashed }
            if !shown.isEmpty { byYear[photos.key / 10_000, default: []] += shown }
        }
        return byYear.sorted { $0.key > $1.key }
    }

    // MARK: Live portraits

    static func isLivePortrait(_ asset: Asset) -> Bool { asset.isLivePhoto && !asset.isTrashed }

    /// The newest Live Photos, up to `limit`, newest first.
    static func livePortraits(_ assets: [Asset], limit: Int = livePortraitsLimit) -> [Asset] {
        Array(newestFirst(assets.filter(isLivePortrait)).prefix(max(0, limit)))
    }

    // MARK: Live portraits layout

    /// The size of a Live portraits frame (the photo, without the gilt border) for a photo of the
    /// given width/height ratio: the same area whatever the shape, so a wide photo is not
    /// bigger than a tall one. Neither side exceeds `maxSide`.
    static func portraitSize(ratio: Double, area: Double, maxSide: Double = 96) -> CGSize {
        let r = ratio.isFinite && ratio > 0 ? min(max(ratio, 0.4), 2.5) : 1
        var h = (area / r).squareRoot()
        var w = h * r
        let over = max(w, h) / maxSide
        if over > 1 { w /= over; h /= over }
        return CGSize(width: w.rounded(), height: h.rounded())
    }

    // MARK: Last trip

    /// The trip's assets that have a location, oldest first.
    static func tripAssets(_ assets: [Asset]) -> [Asset] {
        assets.filter { $0.coordinate != nil && !$0.isTrashed }.sorted {
            $0.fileCreatedAt != $1.fileCreatedAt ? $0.fileCreatedAt < $1.fileCreatedAt : $0.id < $1.id
        }
    }

    /// At most `limit` items spread evenly over `items`, always keeping the first and last.
    static func thinned<T>(_ items: [T], max limit: Int) -> [T] {
        guard limit > 0 else { return [] }
        guard items.count > limit else { return items }
        guard limit > 1 else { return [items[0]] }
        return (0..<limit).map { items[Int((Double($0) * Double(items.count - 1) / Double(limit - 1)).rounded())] }
    }

    /// `count` photos spread along the trip, none at the very start or end (the end carries the pin).
    static func tripPhotos(_ geotagged: [Asset], count: Int = 3) -> [Asset] {
        guard count > 0, !geotagged.isEmpty else { return [] }
        var picked: [Asset] = []
        for i in 1...count {
            let a = geotagged[min(geotagged.count - 1, geotagged.count * i / (count + 1))]
            if !picked.contains(where: { $0.id == a.id }) { picked.append(a) }
        }
        return picked
    }

    static func geoPoint(_ a: Asset) -> GeoPoint? {
        guard a.coordinate != nil, let lat = a.latitude, let lon = a.longitude else { return nil }
        return GeoPoint(lat: lat, lon: lon)
    }

    /// Fits coordinates into a rectangle, keeping their shape (longitude is scaled by the
    /// cosine of the latitude) and centring them inside `inset`.
    struct RouteProjection: Sendable {
        private let minLon: Double
        private let maxLat: Double
        private let lonScale: Double
        private let scale: Double
        private let originX: Double
        private let originY: Double

        init(points: [GeoPoint], size: CGSize, inset: CGFloat = 10) {
            let lats = points.map(\.lat), lons = points.map(\.lon)
            let minLat = lats.min() ?? 0, maxLat = lats.max() ?? 0
            minLon = lons.min() ?? 0
            self.maxLat = maxLat
            lonScale = max(0.1, cos((minLat + maxLat) / 2 * .pi / 180))
            let spanX = ((lons.max() ?? 0) - minLon) * lonScale, spanY = maxLat - minLat
            let availW = max(0, Double(size.width - 2 * inset)), availH = max(0, Double(size.height - 2 * inset))
            var s = Double.infinity
            if spanX > 1e-9 { s = min(s, availW / spanX) }
            if spanY > 1e-9 { s = min(s, availH / spanY) }
            scale = s.isFinite ? s : 0
            originX = Double(inset) + (availW - spanX * scale) / 2
            originY = Double(inset) + (availH - spanY * scale) / 2
        }

        func point(_ p: GeoPoint) -> CGPoint {
            CGPoint(x: originX + (p.lon - minLon) * lonScale * scale, y: originY + (maxLat - p.lat) * scale)
        }
    }

    /// The route through `geotagged` (oldest first) as at most `maxPoints` points inside `size`.
    /// With fewer than two located assets there is no route, so a gentle decorative curve is returned.
    static func routePoints(_ geotagged: [Asset], in size: CGSize, inset: CGFloat = 10, maxPoints: Int = 40)
        -> [CGPoint]
    {
        let coords = geotagged.compactMap(geoPoint)
        guard coords.count >= 2 else {
            return (0..<24).map { i in
                let t = Double(i) / 23 * .pi * 1.6
                return CGPoint(x: size.width * (0.15 + 0.7 * Double(i) / 23), y: size.height * (0.5 + 0.3 * sin(t)))
            }
        }
        let projection = RouteProjection(points: coords, size: size, inset: inset)
        return thinned(coords, max: maxPoints).map(projection.point)
    }

    // MARK: Helpers

    /// Newest capture first; ties broken by id so the order is stable.
    private static func newestFirst(_ assets: [Asset]) -> [Asset] {
        assets.sorted(by: capturesNewestFirst)
    }

    static func capturesNewestFirst(_ lhs: Asset, _ rhs: Asset) -> Bool {
        lhs.fileCreatedAt != rhs.fileCreatedAt ? lhs.fileCreatedAt > rhs.fileCreatedAt : lhs.id < rhs.id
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
    func string(forKey key: String) -> String?
    func set(_ value: String, forKey key: String)
}

extension UserDefaults: SpellPreferenceStore {
    nonisolated func set(_ value: [String], forKey key: String) { set(value as Any?, forKey: key) }
    nonisolated func set(_ value: String, forKey key: String) { set(value as Any?, forKey: key) }
}

/// Home layouts use the same names on both devices.
nonisolated enum SpellLayoutStyle: String, CaseIterable, Sendable {
    case bento, table

    /// The layouts Home can show. Charms is put away on iPad for now.
    static func choices(isPad: Bool) -> [SpellLayoutStyle] { isPad ? [.bento] : allCases }

    /// Regular width alone also matches some phones held sideways.
    static func stationary(isPad: Bool, regular: Bool) -> Bool { isPad && regular }

    /// The name the switch shows and VoiceOver reads. The code and the saved choice say `table` for Charms.
    var title: String {
        switch self {
        case .bento: "Bento"
        case .table: "Charms"
        }
    }
}

/// The user's spell order, hidden spells, tile sizes and layout style, stored on the device (not per server).
nonisolated struct SpellPreferences {
    static let orderKey = "spells.order"
    static let hiddenKey = "spells.hidden"
    /// Only the iPhone layout choice syncs.
    static let layoutKey = "spells.layout"
    static let padLayoutKey = "spells.pad.layout"
    static let sizesKey = "spells.sizes"

    private let store: SpellPreferenceStore
    let isPad: Bool
    private var layoutKey: String { isPad ? Self.padLayoutKey : Self.layoutKey }

    init(store: SpellPreferenceStore = UserDefaults.standard, isPad: Bool = false) {
        self.store = store
        self.isPad = isPad
    }

    struct Arrangement {
        var order: [SpellID]
        var hidden: Set<SpellID>
        var layout: SpellLayoutStyle
        /// Only the sizes the user chose; `size(of:)` fills in the rest.
        var sizes: [SpellID: SpellTileSize] = [:]

        func size(of spell: SpellID) -> SpellTileSize { sizes[spell] ?? spell.usualSize }

        func visible(available: (SpellID) -> Bool) -> [SpellID] {
            order.filter { !hidden.contains($0) && available($0) }
        }

        /// A spell in the + tray: hidden, or one the library can't show yet.
        struct TrayItem: Hashable, Sendable {
            let spell: SpellID
            /// Why it can't be put on Home yet. Nil for one that can.
            let reason: String?
        }

        /// The spells that aren't on Home, in the saved order. Shelved spells are never in it.
        func tray(availability: [SpellID: SpellAvailability]) -> [TrayItem] {
            order.compactMap { spell in
                let info = availability[spell]
                if info?.isAvailable != true {
                    return TrayItem(spell: spell, reason: info?.reason ?? "Not available yet")
                }
                return hidden.contains(spell) ? TrayItem(spell: spell, reason: nil) : nil
            }
        }

        /// Shows a hidden spell again, after all the others.
        mutating func putBack(_ spell: SpellID) {
            hidden.remove(spell)
            order.removeAll { $0 == spell }
            order.append(spell)
        }

        /// The saved order with `spell` moved one place among the spells on Home: before the one shown ahead of
        /// it, or after the one shown behind it. Unchanged at either end.
        func moving(_ spell: SpellID, earlier: Bool, shown: Set<SpellID>) -> [SpellID] {
            let visible = order.filter(shown.contains)
            guard let i = visible.firstIndex(of: spell), visible.indices.contains(earlier ? i - 1 : i + 1) else {
                return order
            }
            let other = visible[earlier ? i - 1 : i + 1]
            var result = order.filter { $0 != spell }
            guard let j = result.firstIndex(of: other) else { return order }
            result.insert(spell, at: earlier ? j : j + 1)
            return result
        }
    }

    var arrangement: Arrangement { Arrangement(order: order, hidden: hidden, layout: layoutStyle, sizes: sizes) }

    /// The saved order with unknown ids and shelved spells dropped, and spells added since it was saved
    /// appended in default order. Without a saved order: the default order.
    var order: [SpellID] {
        var result: [SpellID] = []
        for raw in store.stringArray(forKey: Self.orderKey) ?? [] {
            if let id = SpellID(rawValue: raw), !SpellID.shelved.contains(id), !result.contains(id) {
                result.append(id)
            }
        }
        for id in SpellID.activeOrder where !result.contains(id) { result.append(id) }
        return result
    }

    var hidden: Set<SpellID> {
        Set((store.stringArray(forKey: Self.hiddenKey) ?? []).compactMap(SpellID.init(rawValue:)))
    }

    /// The tile sizes the user chose. Unknown spells and sizes are left out here but stay saved.
    var sizes: [SpellID: SpellTileSize] {
        var sizes: [SpellID: SpellTileSize] = [:]
        for (id, size) in savedSizes {
            if let id = SpellID(rawValue: id), let size = SpellTileSize(rawValue: size) { sizes[id] = size }
        }
        return sizes
    }

    func setSize(_ size: SpellTileSize, of spell: SpellID) {
        var saved = savedSizes
        saved[spell.rawValue] = size.rawValue
        saveSizes(saved)
    }

    /// Spell ids to size names, as saved and synced.
    static func savedSizes(_ string: String) -> [String: String]? {
        try? JSONDecoder().decode([String: String].self, from: Data(string.utf8))
    }

    func saveSizes(_ sizes: [String: String]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(sizes) else { return }
        store.set(String(decoding: data, as: UTF8.self), forKey: Self.sizesKey)
    }

    private var savedSizes: [String: String] { store.string(forKey: Self.sizesKey).flatMap(Self.savedSizes) ?? [:] }

    /// A saved layout this device doesn't offer shows as Bento and stays saved, for when it comes back.
    var layoutStyle: SpellLayoutStyle {
        let saved = store.string(forKey: layoutKey).flatMap(SpellLayoutStyle.init(rawValue:)) ?? .bento
        return SpellLayoutStyle.choices(isPad: isPad).contains(saved) ? saved : .bento
    }

    func setLayoutStyle(_ style: SpellLayoutStyle) {
        store.set(style.rawValue, forKey: layoutKey)
    }

    /// Saves the order. Ids this build doesn't show (unknown or shelved) keep their places.
    func setOrder(_ order: [SpellID]) {
        var raw = order.map(\.rawValue)
        for (index, id) in (store.stringArray(forKey: Self.orderKey) ?? []).enumerated()
        where SpellID(rawValue: id).map(SpellID.shelved.contains) ?? true && !raw.contains(id) {
            raw.insert(id, at: min(index, raw.endIndex))
        }
        store.set(raw, forKey: Self.orderKey)
    }

    func setHidden(_ spell: SpellID, _ isHidden: Bool) {
        var h = hidden
        if isHidden { h.insert(spell) } else { h.remove(spell) }
        setHidden(h)
    }

    func setHidden(_ hidden: Set<SpellID>) {
        let unknown = (store.stringArray(forKey: Self.hiddenKey) ?? []).filter { SpellID(rawValue: $0) == nil }
        store.set(SpellID.defaultOrder.filter(hidden.contains).map(\.rawValue) + unknown, forKey: Self.hiddenKey)
    }

    /// Shows a hidden spell again, at the end of the saved order.
    func putBack(_ spell: SpellID) {
        var arrangement = arrangement
        arrangement.putBack(spell)
        setOrder(arrangement.order)
        setHidden(spell, false)
    }

    /// Spells to show, in order: not hidden and available.
    func visible(available: (SpellID) -> Bool) -> [SpellID] {
        arrangement.visible(available: available)
    }
}
