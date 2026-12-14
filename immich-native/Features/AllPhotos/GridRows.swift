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
        case .months: regular ? 10 : 5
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
        case .months: 8
        case .days: 14
        }
    }
    var zoomedIn: ZoomLevel? { ZoomLevel(rawValue: rawValue + 1) }
    var zoomedOut: ZoomLevel? { ZoomLevel(rawValue: rawValue - 1) }
}

/// A flattened grid row. Flattening lets one `LazyVStack` virtualize everything.
struct GridRow: Identifiable {
    enum Kind {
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

    var assets: [Asset] {
        if case .tiles(let a) = kind { return a }
        return []
    }
}

struct GridLayout {
    let rows: [GridRow]
    /// First row of each bucket (scrub targets).
    let bucketAnchors: [String: String]
    /// Assets per section (select-all).
    let sections: [String: [String]]
    /// Row index by id (prefetch windows).
    let rowIndex: [String: Int]
    /// Row range per bucket (scrub within a month).
    let bucketRanges: [String: Range<Int>]

    static let empty = GridLayout(rows: [], bucketAnchors: [:], sections: [:], rowIndex: [:], bucketRanges: [:])

    init(rows: [GridRow], bucketAnchors: [String: String], sections: [String: [String]], rowIndex: [String: Int]? = nil, bucketRanges: [String: Range<Int>]? = nil) {
        self.rows = rows
        self.bucketAnchors = bucketAnchors
        self.sections = sections
        if let rowIndex, let bucketRanges {
            self.rowIndex = rowIndex
            self.bucketRanges = bucketRanges
        } else {
            var idx: [String: Int] = [:]
            idx.reserveCapacity(rows.count)
            var ranges: [String: Range<Int>] = [:]
            for (i, r) in rows.enumerated() {
                idx[r.id] = i
                let b = r.bucket.id
                if let e = ranges[b] { ranges[b] = e.lowerBound..<(i + 1) } else { ranges[b] = i..<(i + 1) }
            }
            self.rowIndex = idx
            self.bucketRanges = ranges
        }
    }

    static func build(_ buckets: [TimelineBucket], level: ZoomLevel, columns: Int) -> GridLayout {
        var rows: [GridRow] = []
        rows.reserveCapacity(buckets.reduce(0) { $0 + $1.count } / max(1, columns) + buckets.count * 2)
        var anchors: [String: String] = [:]
        var sections: [String: [String]] = [:]
        var lastYear: Int?
        var yearCounts: [Int: Int] = [:]
        if level == .years { for b in buckets { yearCounts[b.year, default: 0] += b.count } }

        for b in buckets {
            let bid = b.id
            switch level {
            case .years:
                let section = "y\(b.year)"
                if lastYear != b.year {
                    rows.append(GridRow(id: "Y\(b.year)", kind: .yearHeader(year: b.year, count: yearCounts[b.year] ?? 0), bucket: b, section: section))
                    lastYear = b.year
                }
                anchors[bid] = rows.last!.id
                appendTiles(b, columns: columns, section: section, into: &rows, sections: &sections)
            case .months:
                let section = "m\(bid)"
                let header = GridRow(id: "M\(bid)", kind: .monthHeader(date: b.date, count: b.count), bucket: b, section: section)
                rows.append(header)
                anchors[bid] = header.id
                appendTiles(b, columns: columns, section: section, into: &rows, sections: &sections)
            case .days:
                if let assets = b.assets {
                    var first = true
                    var i = 0
                    while i < assets.count {
                        let key = LocalClock.dayKey(assets[i].localDate)
                        var j = i
                        while j < assets.count, LocalClock.dayKey(assets[j].localDate) == key { j += 1 }
                        let day = Array(assets[i..<j])
                        var places: [String] = []
                        for a in day { if let c = a.city, !places.contains(c) { places.append(c); if places.count == 2 { break } } }
                        let section = "d\(key)"
                        let header = GridRow(id: "D\(bid)-\(key)", kind: .dayHeader(date: LocalClock.dateFromDayKey(key), places: places, count: day.count), bucket: b, section: section)
                        rows.append(header)
                        if first { anchors[bid] = header.id; first = false }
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
                    if first { anchors[bid] = "M\(bid)" }
                } else {
                    let header = GridRow(id: "M\(bid)", kind: .monthHeader(date: b.date, count: b.count), bucket: b, section: "m\(bid)")
                    rows.append(header)
                    anchors[bid] = header.id
                    appendPlaceholders(b, columns: columns, section: "m\(bid)", into: &rows)
                }
            }
        }
        return GridLayout(rows: rows, bucketAnchors: anchors, sections: sections)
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
    var frames: [String: (frame: CGRect, assets: [Asset], bucket: String)] = [:]
    var tileSize: CGFloat = 0
    /// Pointer-hovered tile (iPad), for Space = Quick Look-style preview.
    var hovered: Asset?
    var spacing: CGFloat = 0
    var leading: CGFloat = 0

    func asset(at p: CGPoint) -> Asset? {
        guard let row = frames.values.first(where: { $0.frame.minY <= p.y && $0.frame.maxY >= p.y }) else { return nil }
        let col = Int((p.x - leading) / max(1, tileSize + spacing))
        return row.assets[safe: col]
    }

    /// Topmost visible asset (fallback anchor).
    func topAsset() -> Asset? {
        frames.values.filter { $0.frame.maxY >= 0 }.min { $0.frame.minY < $1.frame.minY }?.assets.first
    }

    func topRowID() -> String? {
        frames.filter { $0.value.frame.maxY >= 0 }.min { $0.value.frame.minY < $1.value.frame.minY }?.key
    }

    func topBucket() -> String? {
        frames.values.filter { $0.frame.maxY >= 0 }.min { $0.frame.minY < $1.frame.minY }?.bucket
    }
}
