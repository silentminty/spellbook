import SwiftUI

/// The color of a month, taken from its photos' thumbhashes. Shared by Home's "Color of your year"
/// and the All photos jump list and year tabs.
nonisolated enum MonthColors {
    /// Used for a month whose photos have no usable thumbhashes.
    static let neutralHex: [UInt32] = [0x6B4CFF, 0x1FA2A8]
    static var neutral: [Color] { neutralHex.map { Color(hex: $0) } }

    /// Most thumbhashes decoded for one month.
    static let sampleLimit = 16

    /// 2–3 colors for a month as 0xRRGGBB values: the ambient palette code run over up to
    /// `sampleLimit` thumbhashes spread across the month. Pure and thread-safe; run it off the main thread.
    static func hexes(_ assets: [Asset]) -> [UInt32] {
        let withHash = assets.filter { $0.thumbhash != nil }
        guard !withHash.isEmpty else { return neutralHex }
        let n = min(sampleLimit, withHash.count)
        var pixels: [UInt8] = []
        var side = 32
        var used = 0
        for i in 0..<n {
            let a = withHash[i * withHash.count / n]
            guard let hash = a.thumbhash, let rgba = Thumbhash.decode(base64: hash),
                rgba.width * rgba.height * 4 == rgba.pixels.count
            else { continue }
            side = rgba.width
            pixels += rgba.pixels
            used += 1
        }
        guard used > 0 else { return neutralHex }
        return Palette.extract(Thumbhash.RGBA(width: side, height: side * used, pixels: pixels)).colors.map(hex(of:))
    }

    static func colors(_ assets: [Asset]) -> [Color] { hexes(assets).map { Color(hex: $0) } }

    static func hex(of color: Color) -> UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> UInt32 { UInt32((min(1, max(0, v)) * 255).rounded()) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}

/// One month to color: its bucket id, asset count and (when loaded) assets.
nonisolated struct MonthPaletteInput: Sendable {
    let id: String
    let count: Int
    let assets: [Asset]?
}

/// Disk cache of month colors, one small JSON file keyed by bucket id + asset count (like
/// `BucketDiskCache`), so later launches show colors before any month has loaded.
nonisolated struct MonthPaletteCache: Sendable {
    struct Entry: Codable, Equatable, Sendable { let count: Int; let hex: [UInt32] }

    let file: URL

    init(file: URL) { self.file = file }

    /// Lives next to the timeline's bucket JSON, so clearing that cache clears this one.
    init(buckets: BucketDiskCache) { file = buckets.dir.appending(path: "_palettes.json") }

    func read() -> [String: Entry] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    func write(_ entries: [String: Entry]) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: file, options: .atomic)
    }

    /// Colors for a set of months, reusing `cached` entries whose count still matches and computing
    /// the rest from loaded assets. Months that are neither cached nor loaded are left out (the view
    /// shows a faint neutral until they arrive). Cost is O(months + the assets of months not cached):
    /// call it from a background task, never the main actor.
    static func resolve(_ months: [MonthPaletteInput], cached: [String: Entry]) -> Result {
        var colors: [String: [UInt32]] = [:]
        var entries: [String: Entry] = [:]
        var changed = false
        for m in months {
            if let hit = cached[m.id], hit.count == m.count {
                colors[m.id] = hit.hex
                entries[m.id] = hit
            } else if let assets = m.assets, m.count > 0 {
                let hex = MonthColors.hexes(assets)
                colors[m.id] = hex
                entries[m.id] = Entry(count: m.count, hex: hex)
                changed = true
            }
        }
        if entries.count != cached.count { changed = true }  // dropped months
        return Result(colors: colors, entries: entries, changed: changed)
    }

    struct Result: Sendable {
        /// Bucket id → 0xRRGGBB colors.
        let colors: [String: [UInt32]]
        /// What to write back to disk.
        let entries: [String: Entry]
        /// False when `entries` equals what was read, so the caller can skip the write.
        let changed: Bool
    }
}
