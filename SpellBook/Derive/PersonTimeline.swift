import CoreGraphics
import Foundation

nonisolated struct PersonAsset: Identifiable, Sendable, Codable {
    let asset: Asset
    var otherNamedPersonIDs: Set<String> = []
    var faceBox: CGRect?

    var id: String { asset.id }
    var faceArea: CGFloat { faceBox.map { $0.width * $0.height } ?? 0 }
}

/// The picks, shared photos and year sections for one person.
nonisolated struct PersonTimeline: Sendable {
    struct Pick: Identifiable, Sendable {
        enum Reason: String, Sendable {
            case favorite
            case largestFace = "largest face"
            case newest
        }

        let photo: PersonAsset
        let reason: Reason
        var id: String { photo.id }
    }

    struct Partner: Identifiable, Equatable, Sendable {
        let id: String
        let count: Int
    }

    struct Month: Identifiable, Sendable {
        let id: Int  // LocalClock month key
        let assets: [PersonAsset]
        let cover: PersonAsset
    }

    struct Year: Identifiable, Sendable {
        let id: Int
        let count: Int
        let months: [Month]
    }

    let assets: [PersonAsset]
    let picks: [Pick]
    /// Every other named person in this person's photos, most shared first.
    let partners: [Partner]
    let years: [Year]

    init(assets: [PersonAsset]) {
        let visible = assets.filter { !$0.asset.isTrashed }.sorted(by: Self.oldestFirst)
        self.assets = visible
        let byMonth = Dictionary(grouping: visible) { LocalClock.monthKey($0.asset.localDate) }
        let monthKeys = byMonth.keys.sorted()
        let rankedPicks = byMonth.mapValues(Self.monthlyPicks)
        let onePerMonth = rankedPicks.values.reduce(0) { $0 + $1.count } > 120
        var allPicks: [Pick] = []
        var months: [Month] = []
        for key in monthKeys {
            guard let entries = byMonth[key], let newest = entries.last, let ranked = rankedPicks[key] else { continue }
            let picks = ranked.prefix(onePerMonth ? 1 : 2).sorted { Self.oldestFirst($0.photo, $1.photo) }
            allPicks.append(contentsOf: picks)
            let cover = picks.first?.photo ?? newest
            months.append(Month(id: key, assets: entries, cover: cover))
        }
        picks = allPicks

        let byYear = Dictionary(grouping: months) { $0.id / 100 }
        years = byYear.map { year, months in
            Year(id: year, count: months.reduce(0) { $0 + $1.assets.count }, months: months)
        }.sorted { $0.id < $1.id }

        var counts: [String: Int] = [:]
        for entry in visible where entry.asset.isImage {
            for id in entry.otherNamedPersonIDs {
                counts[id, default: 0] += 1
            }
        }
        partners = Array(
            counts.map { Partner(id: $0.key, count: $0.value) }.sorted {
                if $0.count != $1.count { return $0.count > $1.count }
                return $0.id < $1.id
            })
    }

    /// Other people picked on the People page. With: photos that show all of them (others allowed).
    /// Only: photos of exactly them, with no other named person. With nobody picked, that is this person alone.
    struct Together: Hashable, Sendable {
        var ids: [String] = []
        var only = false
        var isEmpty: Bool { ids.isEmpty }
        /// Whether it leaves any photo out.
        var limits: Bool { only || !ids.isEmpty }

        func matches(_ entry: PersonAsset) -> Bool {
            matches(entry.otherNamedPersonIDs, wanted: Set(ids))
        }

        /// Accepts the already prepared selection when matching a whole library.
        func matches(_ people: Set<String>, wanted: Set<String>) -> Bool {
            only ? people == wanted : wanted.isSubset(of: people)
        }
    }

    /// The same person's timeline limited to the photos `filter` matches.
    func together(_ filter: Together) -> PersonTimeline {
        !filter.limits ? self : PersonTimeline(assets: assets.filter(filter.matches))
    }

    /// A photo can leave the picks after a rehang. In that case stay at its point in time.
    func pickIndex(near photo: PersonAsset?) -> Int? {
        guard let photo else { return picks.indices.last }
        return picks.firstIndex { $0.id == photo.id }
            ?? picks.firstIndex { $0.photo.asset.localDate >= photo.asset.localDate }
            ?? picks.indices.last
    }

    /// There is no wall to switch to for a timeline without portrait picks.
    var wallSubtitle: String? {
        guard let first = picks.first, let last = picks.last else { return nil }
        let start = LocalClock.year(first.photo.asset.localDate)
        let end = LocalClock.year(last.photo.asset.localDate)
        let years = start == end ? String(start) : "\(start) to \(end)"
        let portraits = picks.count == 1 ? "1 portrait" : "\(picks.count.formatted()) portraits"
        return "\(portraits) on the wall · \(years)"
    }

    /// Jan…Dec of `year`, each with its month of photos when there is one.
    func monthSlots(in year: Int) -> [(key: Int, month: Month?)] {
        let months = years.first { $0.id == year }?.months ?? []
        return (1...12).map { number in
            let key = year * 100 + number
            return (key, months.first { $0.id == key })
        }
    }

    private static func monthlyPicks(_ entries: [PersonAsset]) -> [Pick] {
        let photos = entries.filter { $0.asset.isImage }
        let withLargeFaces = photos.filter { $0.faceArea >= 0.01 }
        let ranked = (withLargeFaces.isEmpty ? photos : withLargeFaces).sorted {
            if $0.asset.isFavorite != $1.asset.isFavorite { return $0.asset.isFavorite }
            if $0.faceArea != $1.faceArea { return $0.faceArea > $1.faceArea }
            if $0.asset.localDate != $1.asset.localDate { return $0.asset.localDate > $1.asset.localDate }
            if $0.asset.fileCreatedAt != $1.asset.fileCreatedAt {
                return $0.asset.fileCreatedAt > $1.asset.fileCreatedAt
            }
            return $0.id < $1.id
        }
        guard let first = ranked.first else { return [] }
        var picks = [pick(first, over: ranked.dropFirst().first)]
        let firstDay = LocalClock.dayKey(first.asset.localDate)
        let otherDays = ranked.dropFirst().filter { LocalClock.dayKey($0.asset.localDate) != firstDay }
        if let second = otherDays.first {
            picks.append(pick(second, over: otherDays.dropFirst().first))
        }
        return picks
    }

    private static func pick(_ photo: PersonAsset, over next: PersonAsset?) -> Pick {
        if photo.asset.isFavorite { return Pick(photo: photo, reason: .favorite) }
        if let next, photo.faceArea > next.faceArea { return Pick(photo: photo, reason: .largestFace) }
        return Pick(photo: photo, reason: .newest)
    }

    private static func oldestFirst(_ lhs: PersonAsset, _ rhs: PersonAsset) -> Bool {
        if lhs.asset.localDate != rhs.asset.localDate { return lhs.asset.localDate < rhs.asset.localDate }
        if lhs.asset.fileCreatedAt != rhs.asset.fileCreatedAt {
            return lhs.asset.fileCreatedAt < rhs.asset.fileCreatedAt
        }
        return lhs.id < rhs.id
    }
}

/// Names for the People page's With / Only filter.
nonisolated enum PeopleNames {
    /// "Leo", "Leo & Nana", "Leo, Nana & Sam".
    static func joined(_ names: [String]) -> String {
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " & " + last
    }

    /// "Maya", "Only Maya", "Maya with Leo & Nana", or "Only Maya & Leo".
    static func with(_ name: String, _ others: [String], only: Bool) -> String {
        if only { return "Only " + joined([name] + others) }
        return others.isEmpty ? name : "\(name) with \(joined(others))"
    }
}
