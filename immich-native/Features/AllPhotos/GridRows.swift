import SwiftUI

enum ZoomLevel: Int, CaseIterable, Identifiable {
    case years, months, days
    /// Months mosaic at five across (iPad 10). Appended so the stored raw values of the older levels never change.
    /// Only the All photos grid has it; `TimelineGrid` (Trash, iPad Home) uses `timelineLevels`.
    case months5
    var id: Int { rawValue }
    /// The levels `TimelineGrid` offers.
    static let timelineLevels: [ZoomLevel] = [.years, .months, .days]
    /// Levels drawn as the living mosaic (month word, hero, tiles beside it, plain rows).
    var isMosaic: Bool { self == .months || self == .months5 }
    /// `@AppStorage` key for the All photos grid's level, shared by the grid and the iPhone dial.
    static let storageKey = "allPhotos.level"
    var title: String {
        switch self {
        case .years: "Years"
        case .months: "Months"
        case .months5: "Months"
        case .days: "Days"
        }
    }
    func columns(regular: Bool) -> Int {
        switch self {
        case .years: regular ? 24 : 14
        case .months: regular ? 8 : 4
        case .months5: regular ? 10 : 5
        case .days: regular ? 6 : 3
        }
    }
    var spacing: CGFloat {
        switch self {
        case .years: 1.5
        case .months, .months5: 3
        case .days: 4
        }
    }
    var tileRadius: CGFloat {
        switch self {
        case .years: 3
        case .months, .months5: 4
        case .days: 14
        }
    }
    /// Longest side to decode thumbnails at (nil: full thumbnail). Years tiles are ~26 pt wide.
    var thumbnailMaxPixel: Int? { self == .years ? 96 : nil }
}

/// A flattened grid row. Flattening lets one `LazyVStack` virtualize everything.
struct GridRow: Identifiable, Equatable {
    enum Kind: Equatable {
        case yearHeader(year: Int, count: Int)
        case monthHeader(date: Date, count: Int)
        case dayHeader(date: Date, places: [String], count: Int)
        case tiles([Asset])
        case placeholder(columns: Int)
    }
    let id: String
    let kind: Kind
    let bucket: TimelineBucket
    /// Section key for "select all in section" (year, month or day key).
    let section: String

    /// The photos a row shows, in reading order.
    var assets: [Asset] {
        if case .tiles(let a) = kind { return a }
        return []
    }

    /// Same id, section and content. The bucket is compared by id: its mutable state
    /// (`assets`, `count`) reaches the grid through the rows built from it.
    static func == (a: GridRow, b: GridRow) -> Bool {
        a.id == b.id && a.section == b.section && a.bucket.id == b.bucket.id && a.kind == b.kind
    }
}

/// Rows built for each bucket, kept between layout builds so that a bucket loading (or the grid
/// rebuilding for any other reason) only rebuilds the buckets that changed.
final class LayoutCache {
    struct Entry {
        let version: Int
        let rows: [GridRow]
        /// Scroll target for the bucket; nil when it is the row just before the bucket's own rows (Years).
        let anchor: String?
        let sections: [String: [String]]
    }
    fileprivate var level: ZoomLevel?
    fileprivate var columns = 0
    fileprivate var entries: [String: Entry] = [:]
}

struct GridLayout {
    let rows: [GridRow]
    /// First row of each bucket (scrub targets).
    let bucketAnchors: [String: String]
    /// Row index by id (prefetch windows).
    let rowIndex: [String: Int]
    /// Row range per bucket (scrub within a month).
    let bucketRanges: [String: Range<Int>]
    /// Assets per section for select-all, kept per bucket and joined only when asked.
    private let sectionParts: [[String: [String]]]

    static let empty = GridLayout(rows: [], bucketAnchors: [:], rowIndex: [:], bucketRanges: [:], sectionParts: [])

    /// Asset ids of a section (year, month or day key as in `GridRow.section`).
    func assetIDs(inSection section: String) -> [String]? {
        var out: [String]?
        for part in sectionParts {
            if let ids = part[section] { out = (out ?? []) + ids }
        }
        return out
    }

    static func build(_ buckets: [TimelineBucket], level: ZoomLevel, columns: Int, cache: LayoutCache? = nil)
        -> GridLayout
    {
        let cache = cache ?? LayoutCache()
        if cache.level != level || cache.columns != columns {
            cache.entries = [:]
            cache.level = level
            cache.columns = columns
        }
        var rows: [GridRow] = []
        rows.reserveCapacity(buckets.reduce(0) { $0 + $1.shownCount } / max(1, columns) + buckets.count * 2)
        var anchors: [String: String] = [:]
        var ranges: [String: Range<Int>] = [:]
        var parts: [[String: [String]]] = []
        parts.reserveCapacity(buckets.count)
        var lastYear: Int?
        var yearCounts: [Int: Int] = [:]
        if level == .years { for b in buckets { yearCounts[b.year, default: 0] += b.shownCount } }
        var live = Set<String>()

        for b in buckets {
            live.insert(b.id)
            if level == .years, lastYear != b.year {
                rows.append(
                    GridRow(
                        id: "Y\(b.year)", kind: .yearHeader(year: b.year, count: yearCounts[b.year] ?? 0), bucket: b,
                        section: "y\(b.year)"))
                lastYear = b.year
            }
            let entry: LayoutCache.Entry
            if let hit = cache.entries[b.id], hit.version == b.version {
                entry = hit
            } else {
                entry = bucketEntry(b, level: level, columns: columns)
                cache.entries[b.id] = entry
            }
            anchors[b.id] = entry.anchor ?? rows.last?.id
            ranges[b.id] = rows.count..<(rows.count + entry.rows.count)
            rows.append(contentsOf: entry.rows)
            parts.append(entry.sections)
        }
        if cache.entries.count > live.count { cache.entries = cache.entries.filter { live.contains($0.key) } }

        var index: [String: Int] = [:]
        index.reserveCapacity(rows.count)
        for (i, r) in rows.enumerated() { index[r.id] = i }
        return GridLayout(
            rows: rows, bucketAnchors: anchors, rowIndex: index, bucketRanges: ranges, sectionParts: parts)
    }

    /// The rows of one bucket at one level. Year headers are added by the caller: they depend on the neighbors.
    private static func bucketEntry(_ b: TimelineBucket, level: ZoomLevel, columns: Int) -> LayoutCache.Entry {
        var rows: [GridRow] = []
        var sections: [String: [String]] = [:]
        var anchor: String?
        let bid = b.id
        switch level {
        case .years:
            appendTiles(b, columns: columns, section: "y\(b.year)", into: &rows, sections: &sections)
        case .months, .months5:
            let section = "m\(bid)"
            let header = GridRow(
                id: "M\(bid)", kind: .monthHeader(date: b.date, count: b.shownCount), bucket: b, section: section)
            rows.append(header)
            anchor = header.id
            appendTiles(b, columns: columns, section: section, into: &rows, sections: &sections)
        case .days:
            if let assets = b.shown {
                var i = 0
                // One calendar lookup per asset: the day key of the run being collected.
                var keys: [Int] = []
                keys.reserveCapacity(assets.count)
                for a in assets { keys.append(LocalClock.dayKey(a.localDate)) }
                while i < assets.count {
                    let key = keys[i]
                    var j = i
                    while j < assets.count, keys[j] == key { j += 1 }
                    let day = Array(assets[i..<j])
                    var places: [String] = []
                    for a in day {
                        if let c = a.city, !places.contains(c) { places.append(c); if places.count == 2 { break } }
                    }
                    let section = "d\(key)"
                    let header = GridRow(
                        id: "D\(bid)-\(key)",
                        kind: .dayHeader(date: LocalClock.dateFromDayKey(key), places: places, count: day.count),
                        bucket: b, section: section)
                    rows.append(header)
                    if anchor == nil { anchor = header.id }
                    sections[section, default: []].append(contentsOf: day.map(\.id))
                    var r = 0
                    var k = 0
                    while k < day.count {
                        let chunk = Array(day[k..<min(k + columns, day.count)])
                        rows.append(
                            GridRow(id: "T\(bid)-\(key)-\(r)", kind: .tiles(chunk), bucket: b, section: section))
                        k += columns; r += 1
                    }
                    i = j
                }
                if anchor == nil { anchor = "M\(bid)" }
            } else {
                let header = GridRow(
                    id: "M\(bid)", kind: .monthHeader(date: b.date, count: b.shownCount), bucket: b, section: "m\(bid)")
                rows.append(header)
                anchor = header.id
                appendPlaceholders(b, columns: columns, section: "m\(bid)", into: &rows)
            }
        }
        return LayoutCache.Entry(version: b.version, rows: rows, anchor: anchor, sections: sections)
    }

    private static func appendTiles(
        _ b: TimelineBucket, columns: Int, section: String, into rows: inout [GridRow],
        sections: inout [String: [String]]
    ) {
        guard let assets = b.shown else {
            appendPlaceholders(b, columns: columns, section: section, into: &rows)
            return
        }
        sections[section, default: []].append(contentsOf: assets.map(\.id))
        var r = 0
        var k = 0
        while k < assets.count {
            let chunk = Array(assets[k..<min(k + columns, assets.count)])
            rows.append(GridRow(id: "T\(b.id)-\(r)", kind: .tiles(chunk), bucket: b, section: section))
            k += columns; r += 1
        }
    }

    private static func appendPlaceholders(
        _ b: TimelineBucket, columns: Int, section: String, into rows: inout [GridRow]
    ) {
        let n = Int((Double(b.shownCount) / Double(columns)).rounded(.up))
        for r in 0..<n {
            let cols = r == n - 1 ? b.shownCount - r * columns : columns
            rows.append(GridRow(id: "P\(b.id)-\(r)", kind: .placeholder(columns: cols), bucket: b, section: section))
        }
    }

    func rowID(containing assetID: String) -> String? {
        rows.first { $0.assets.contains { $0.id == assetID } }?.id
    }
}

/// Row frames in viewport coordinates, for pinch anchoring and drag-select.
/// Not observable on purpose: updating it must not re-render the grid.
final class RowFrameRegistry {
    var frames: [String: (frame: CGRect, row: GridRow)] = [:]
    var tileSize: CGFloat = 0
    /// Pointer-hovered tile (iPad), for Space = Quick Look-style preview.
    var hovered: Asset?
    var spacing: CGFloat = 0
    var leading: CGFloat = 0

    func asset(at p: CGPoint) -> Asset? {
        guard let entry = frames.values.first(where: { $0.frame.minY <= p.y && $0.frame.maxY >= p.y }) else {
            return nil
        }
        let col = Int((p.x - leading) / max(1, tileSize + spacing))
        return entry.row.assets[safe: col]
    }

    /// Topmost visible asset (fallback anchor).
    func topAsset() -> Asset? {
        frames.values.filter { $0.frame.maxY >= 0 }.min { $0.frame.minY < $1.frame.minY }?.row.assets.first
    }

    func topRowID() -> String? {
        frames.filter { $0.value.frame.maxY >= 0 }.min { $0.value.frame.minY < $1.value.frame.minY }?.key
    }

    func topBucket() -> String? {
        frames.values.filter { $0.frame.maxY >= 0 }.min { $0.frame.minY < $1.frame.minY }?.row.bucket.id
    }
}
