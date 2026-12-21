import SwiftUI

enum ZoomLevel: Int, CaseIterable, Identifiable {
    case years, months, days
    var id: Int { rawValue }
    /// `@AppStorage` key for the All photos grid's level, shared by the grid and the iPhone dial.
    static let storageKey = "allPhotos.level"
    var title: String {
        switch self {
        case .years: "Years"
        case .months: "Months"
        case .days: "Days"
        }
    }
    func columns(regular: Bool) -> Int {
        switch self {
        case .years: regular ? 24 : 14
        case .months: regular ? 8 : 4
        case .days: regular ? 6 : 3
        }
    }
    var spacing: CGFloat {
        switch self {
        case .years: 1.5
        case .months: 3
        case .days: 4
        }
    }
    var tileRadius: CGFloat {
        switch self {
        case .years: 3
        case .months: 4
        case .days: 14
        }
    }
    /// Longest side to decode thumbnails at (nil: full thumbnail). Years tiles are ~26 pt wide.
    var thumbnailMaxPixel: Int? { self == .years ? 96 : nil }
    var zoomedIn: ZoomLevel? { ZoomLevel(rawValue: rawValue + 1) }
    var zoomedOut: ZoomLevel? { ZoomLevel(rawValue: rawValue - 1) }
}

/// A flattened grid row. Flattening lets one `LazyVStack` virtualize everything.
struct GridRow: Identifiable, Equatable {
    enum Kind: Equatable {
        case yearHeader(year: Int, count: Int)
        case monthHeader(date: Date, count: Int)
        /// Months in the mosaic: the huge thin month word. `first` is the newest month (it shows the "tap to jump" hint).
        case mosaicHeader(date: Date, count: Int, first: Bool)
        /// The first rows of a month in the mosaic: a 2×2 live tile (`picks`) with `tiles` beside it, two rows tall.
        case heroBlock(picks: [Asset], tiles: [Asset], leading: Bool, columns: Int, count: Int)
        case dayHeader(date: Date, places: [String], count: Int)
        case tiles([Asset])
        case placeholder(columns: Int)
    }
    let id: String
    let kind: Kind
    let bucket: TimelineBucket
    /// Section key for "select all in section" (year, month or day key).
    let section: String

    /// The photos a row shows, in reading order. A hero block starts with its first pick, which is not in the normal flow.
    var assets: [Asset] {
        switch kind {
        case .tiles(let a): return a
        case .heroBlock(let picks, let tiles, _, _, _): return (picks.first.map { [$0] } ?? []) + tiles
        default: return []
        }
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
    fileprivate var mosaic = false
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

    /// `mosaic` gives Months the huge month words and hero blocks (All photos); Trash and iPad Home keep plain month rows.
    static func build(_ buckets: [TimelineBucket], level: ZoomLevel, columns: Int, mosaic: Bool = false, cache: LayoutCache? = nil) -> GridLayout {
        let cache = cache ?? LayoutCache()
        if cache.level != level || cache.columns != columns || cache.mosaic != mosaic {
            cache.entries = [:]
            cache.level = level
            cache.columns = columns
            cache.mosaic = mosaic
        }
        var rows: [GridRow] = []
        rows.reserveCapacity(buckets.reduce(0) { $0 + $1.count } / max(1, columns) + buckets.count * 2)
        var anchors: [String: String] = [:]
        var ranges: [String: Range<Int>] = [:]
        var parts: [[String: [String]]] = []
        parts.reserveCapacity(buckets.count)
        var lastYear: Int?
        var yearCounts: [Int: Int] = [:]
        if level == .years { for b in buckets { yearCounts[b.year, default: 0] += b.count } }
        var live = Set<String>()

        for b in buckets {
            live.insert(b.id)
            if level == .years, lastYear != b.year {
                rows.append(GridRow(id: "Y\(b.year)", kind: .yearHeader(year: b.year, count: yearCounts[b.year] ?? 0), bucket: b, section: "y\(b.year)"))
                lastYear = b.year
            }
            let entry: LayoutCache.Entry
            if let hit = cache.entries[b.id], hit.version == b.version {
                entry = hit
            } else {
                entry = bucketEntry(b, level: level, columns: columns, mosaic: mosaic)
                cache.entries[b.id] = entry
            }
            anchors[b.id] = entry.anchor ?? rows.last?.id
            ranges[b.id] = rows.count..<(rows.count + entry.rows.count)
            if mosaic, level == .months, b === buckets.first, let head = entry.rows.first, case .mosaicHeader(let d, let c, _) = head.kind {
                // The newest month carries the hint; the cached rows stay valid when a newer month arrives.
                rows.append(GridRow(id: head.id, kind: .mosaicHeader(date: d, count: c, first: true), bucket: b, section: head.section))
                rows.append(contentsOf: entry.rows.dropFirst())
            } else {
                rows.append(contentsOf: entry.rows)
            }
            parts.append(entry.sections)
        }
        if cache.entries.count > live.count { cache.entries = cache.entries.filter { live.contains($0.key) } }

        var index: [String: Int] = [:]
        index.reserveCapacity(rows.count)
        for (i, r) in rows.enumerated() { index[r.id] = i }
        return GridLayout(rows: rows, bucketAnchors: anchors, rowIndex: index, bucketRanges: ranges, sectionParts: parts)
    }

    /// The rows of one bucket at one level. Year headers are added by the caller: they depend on the neighbors.
    private static func bucketEntry(_ b: TimelineBucket, level: ZoomLevel, columns: Int, mosaic: Bool) -> LayoutCache.Entry {
        var rows: [GridRow] = []
        var sections: [String: [String]] = [:]
        var anchor: String?
        let bid = b.id
        switch level {
        case .years:
            appendTiles(b, columns: columns, section: "y\(b.year)", into: &rows, sections: &sections)
        case .months:
            let section = "m\(bid)"
            let kind: GridRow.Kind = mosaic ? .mosaicHeader(date: b.date, count: b.count, first: false) : .monthHeader(date: b.date, count: b.count)
            let header = GridRow(id: "M\(bid)", kind: kind, bucket: b, section: section)
            rows.append(header)
            anchor = header.id
            if mosaic {
                appendMosaic(b, columns: columns, section: section, into: &rows, sections: &sections)
            } else {
                appendTiles(b, columns: columns, section: section, into: &rows, sections: &sections)
            }
        case .days:
            if let assets = b.assets {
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
                    for a in day { if let c = a.city, !places.contains(c) { places.append(c); if places.count == 2 { break } } }
                    let section = "d\(key)"
                    let header = GridRow(id: "D\(bid)-\(key)", kind: .dayHeader(date: LocalClock.dateFromDayKey(key), places: places, count: day.count), bucket: b, section: section)
                    rows.append(header)
                    if anchor == nil { anchor = header.id }
                    sections[section, default: []].append(contentsOf: day.map(\.id))
                    var r = 0
                    var k = 0
                    while k < day.count {
                        let chunk = Array(day[k..<min(k + columns, day.count)])
                        rows.append(GridRow(id: "T\(bid)-\(key)-\(r)", kind: .tiles(chunk), bucket: b, section: section))
                        k += columns; r += 1
                    }
                    i = j
                }
                if anchor == nil { anchor = "M\(bid)" }
            } else {
                let header = GridRow(id: "M\(bid)", kind: .monthHeader(date: b.date, count: b.count), bucket: b, section: "m\(bid)")
                rows.append(header)
                anchor = header.id
                appendPlaceholders(b, columns: columns, section: "m\(bid)", into: &rows)
            }
        }
        return LayoutCache.Entry(version: b.version, rows: rows, anchor: anchor, sections: sections)
    }

    private static func appendTiles(_ b: TimelineBucket, columns: Int, section: String, into rows: inout [GridRow], sections: inout [String: [String]]) {
        guard let assets = b.assets else {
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

    /// A month in the mosaic: a hero block (two rows tall), then the rest in plain rows. The first pick leaves the
    /// normal flow so no photo shows twice at rest; picks two and three stay in it. A month with no image has no hero.
    private static func appendMosaic(_ b: TimelineBucket, columns: Int, section: String, into rows: inout [GridRow], sections: inout [String: [String]]) {
        guard let assets = b.assets else {
            appendMosaicPlaceholders(b, columns: columns, section: section, into: &rows)
            return
        }
        let picks = MosaicHero.picks(assets)
        guard let first = picks.first, columns >= 3 else {
            appendTiles(b, columns: columns, section: section, into: &rows, sections: &sections)
            return
        }
        sections[section, default: []].append(contentsOf: assets.map(\.id))
        let flow = assets.filter { $0.id != first.id }
        let beside = heroBesideCount(columns: columns)
        let month = LocalClock.monthKey(b.date) % 100
        rows.append(GridRow(id: "H\(b.id)", kind: .heroBlock(picks: picks, tiles: Array(flow.prefix(beside)), leading: MosaicHero.heroLeading(month: month, besideFilled: flow.count >= beside),
                                                            columns: columns, count: b.count), bucket: b, section: section))
        var r = 0
        var k = beside
        while k < flow.count {
            rows.append(GridRow(id: "T\(b.id)-\(r)", kind: .tiles(Array(flow[k..<min(k + columns, flow.count)])), bucket: b, section: section))
            k += columns; r += 1
        }
    }

    /// Tiles beside the hero: the two rows left of (or right of) its two columns.
    static func heroBesideCount(columns: Int) -> Int { max(0, columns - 2) * 2 }

    /// Placeholders with the height the loaded month will have: two rows for the hero block, then the rest.
    private static func appendMosaicPlaceholders(_ b: TimelineBucket, columns: Int, section: String, into rows: inout [GridRow]) {
        guard b.count > 0 else { return }
        let beside = heroBesideCount(columns: columns)
        let rest = max(0, b.count - 1 - beside)
        let n = 2 + Int((Double(rest) / Double(columns)).rounded(.up))
        for r in 0..<n {
            let cols = r < 2 ? min(columns, max(1, b.count - r * columns)) : min(columns, max(1, rest - (r - 2) * columns))
            rows.append(GridRow(id: "P\(b.id)-\(r)", kind: .placeholder(columns: cols), bucket: b, section: section))
        }
    }

    private static func appendPlaceholders(_ b: TimelineBucket, columns: Int, section: String, into rows: inout [GridRow]) {
        let n = Int((Double(b.count) / Double(columns)).rounded(.up))
        for r in 0..<n {
            let cols = r == n - 1 ? b.count - r * columns : columns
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
        guard let entry = frames.values.first(where: { $0.frame.minY <= p.y && $0.frame.maxY >= p.y }) else { return nil }
        let x = p.x - leading
        if case .heroBlock(let picks, let tiles, let heroLeading, let columns, _) = entry.row.kind {
            return HeroBlockGeometry.asset(x: x, y: p.y - entry.frame.minY, tile: tileSize, spacing: spacing,
                                           columns: columns, heroLeading: heroLeading, picks: picks, tiles: tiles)
        }
        let col = Int(x / max(1, tileSize + spacing))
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

/// Where the photos sit inside a hero block: the 2×2 hero on one side, the other tiles in two rows beside it.
enum HeroBlockGeometry {
    /// Width of the tiles beside the hero.
    static func besideWidth(columns: Int, tile: CGFloat, spacing: CGFloat) -> CGFloat {
        let n = CGFloat(max(0, columns - 2))
        return n * tile + max(0, n - 1) * spacing
    }

    /// The photo at (`x`, `y`), measured from the block's top-leading corner. The hero answers with its first pick.
    static func asset(x: CGFloat, y: CGFloat, tile: CGFloat, spacing: CGFloat, columns: Int, heroLeading: Bool, picks: [Asset], tiles: [Asset]) -> Asset? {
        let pitch = tile + spacing
        let besideCols = max(0, columns - 2)
        guard pitch > 0, besideCols > 0, x >= 0, y >= 0 else { return nil }
        let heroWidth = 2 * tile + spacing
        let bx: CGFloat
        if heroLeading {
            if x < heroWidth { return picks.first }
            bx = x - heroWidth - spacing
        } else {
            let besideEnd = besideWidth(columns: columns, tile: tile, spacing: spacing)
            if x > besideEnd + spacing { return picks.first }
            bx = x
        }
        guard bx >= 0 else { return nil }
        let col = Int(bx / pitch)
        guard col < besideCols, bx - CGFloat(col) * pitch <= tile else { return nil }
        let row = y < pitch ? 0 : 1
        guard row == 1 ? y - pitch <= tile : y <= tile else { return nil }
        return tiles[safe: row * besideCols + col]
    }
}
