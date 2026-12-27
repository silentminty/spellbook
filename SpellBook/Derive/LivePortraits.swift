import CoreGraphics
import Foundation

/// Geometry in wall coordinates. Frames are in room order, with increasing centers along the wall.
nonisolated struct LivePortraitWall: Equatable, Sendable {
    struct Frame: Equatable, Sendable {
        let assetID: String
        /// The photo rect. The rail is at y = 0 and label space is below each rect.
        let rect: CGRect
        let hangsFromRail: Bool
    }

    struct Bay: Equatable, Sendable {
        let minX: CGFloat
        let maxX: CGFloat
        let frameRange: Range<Int>
    }

    struct YearPlaque: Equatable, Sendable {
        let year: Int
        /// The center of the plaque slot.
        let x: CGFloat
        let firstAssetID: String
    }

    let frames: [Frame]
    let bays: [Bay]
    let plaques: [YearPlaque]
    let width: CGFloat
    private let frameIndices: [String: Int]
    /// A custom hang can keep areas without frames reachable at either end.
    private var centerRange: ClosedRange<CGFloat>?
    /// The zoom this wall was drawn at (see `zoomed`); 1 for a fresh layout.
    private(set) var scale: CGFloat = 1
    /// How far a zoomed-out wall's frames are moved down to sit in the middle.
    private(set) var offsetY: CGFloat = 0

    /// How far the wall can be pinched out, to see whole years.
    static let minZoom: CGFloat = 0.5

    /// How far the wall can be pinched in: until a typical frame (the median height) almost fills the wall's
    /// height, at least 1.5× and at most 6×. Call it on a fresh layout (scale 1).
    func maxZoom(height: CGFloat) -> CGFloat {
        let heights = frames.map(\.rect.height).sorted()
        guard !heights.isEmpty, height > 0 else { return 1.5 }
        let median = heights[heights.count / 2]
        guard median > 0 else { return 1.5 }
        return min(6, max(1.5, height * 0.9 / median))
    }

    /// The zoom steps the − and + buttons move through: 0.5, 0.75, 1, then ×1.5 a step, ending at `max`.
    static func zoomLevels(max: CGFloat) -> [CGFloat] {
        var levels: [CGFloat] = [minZoom, 0.75, 1]
        var level: CGFloat = 1.5
        while level < max - 0.2 {
            levels.append(level)
            level *= 1.5
        }
        if max > 1 { levels.append(max) }
        return levels
    }

    /// The next step in or out from `zoom`, or nil at the end.
    static func nextZoom(from zoom: CGFloat, max: CGFloat, zoomingIn: Bool) -> CGFloat? {
        let levels = zoomLevels(max: max)
        return zoomingIn ? levels.first { $0 > zoom + 0.01 } : levels.last { $0 < zoom - 0.01 }
    }

    /// The same hang at another size: every rect and position scaled by `scale`. Below 1 the frames move down
    /// so the wall sits in the middle of `height`. Call it on a fresh layout (scale 1).
    func zoomed(_ scale: CGFloat, height: CGFloat) -> LivePortraitWall {
        guard scale.isFinite, scale > 0, scale != 1 else { return self }
        let offsetY = Self.zoomOffsetY(height: height, scale: scale)
        let frames = frames.map { frame in
            let r = frame.rect
            return Frame(
                assetID: frame.assetID,
                rect: CGRect(
                    x: r.minX * scale, y: r.minY * scale + offsetY, width: r.width * scale, height: r.height * scale),
                hangsFromRail: frame.hangsFromRail)
        }
        return LivePortraitWall(
            frames: frames,
            bays: bays.map { Bay(minX: $0.minX * scale, maxX: $0.maxX * scale, frameRange: $0.frameRange) },
            plaques: plaques.map { YearPlaque(year: $0.year, x: $0.x * scale, firstAssetID: $0.firstAssetID) },
            width: width * scale, frameIndices: frameIndices,
            centerRange: centerRange.map { ($0.lowerBound * scale)...($0.upperBound * scale) },
            scale: scale, offsetY: offsetY
        )
    }

    /// How far a zoomed-out wall's frames move down to sit in the middle; 0 at 1× and above.
    static func zoomOffsetY(height: CGFloat, scale: CGFloat) -> CGFloat {
        scale < 1 ? height * (1 - scale) / 2 : 0
    }

    /// The scroll offset at zoom `to` that keeps still the wall point under `anchorX` (in the viewport), given the
    /// scroll offset at zoom `from`. Call it on a fresh layout (scale 1).
    func zoomScrollOffset(from: CGFloat, offset: CGFloat, to: CGFloat, anchorX: CGFloat, viewportWidth: CGFloat)
        -> CGFloat
    {
        guard from > 0, to > 0, let centers = centeringRange else { return 0 }
        let oldInsets = Self.centeringInsets(centers, width: width, scale: from, viewportWidth: viewportWidth)
        let newInsets = Self.centeringInsets(centers, width: width, scale: to, viewportWidth: viewportWidth)
        let point = (offset + anchorX - oldInsets.leading) / from
        let content = max(viewportWidth, newInsets.leading + width * to + newInsets.trailing)
        return min(max(0, point * to + newInsets.leading - anchorX), content - viewportWidth)
    }

    /// The vertical scroll offset at zoom `to` that keeps still the wall point under `anchorY`. Zoomed in, the
    /// wall is `height × zoom` tall and scrolls up and down; at 1× and below it doesn't scroll.
    static func zoomScrollOffsetY(height: CGFloat, from: CGFloat, offset: CGFloat, to: CGFloat, anchorY: CGFloat)
        -> CGFloat
    {
        guard from > 0, to > 0 else { return 0 }
        let point = (offset + anchorY - zoomOffsetY(height: height, scale: from)) / from
        let target = point * to + zoomOffsetY(height: height, scale: to) - anchorY
        return min(max(0, target), max(0, height * to - height))
    }

    /// Lays out the supplied assets in wall order, skipping trash and starting a new bay at each local year boundary.
    static func layout(assets: [Asset], height: CGFloat) -> LivePortraitWall {
        guard height.isFinite, height >= 12 else {
            return LivePortraitWall(frames: [], bays: [], plaques: [], width: 0, frameIndices: [:])
        }

        let edge: CGFloat = 24
        let gap: CGFloat = 28
        let plaqueWidth: CGFloat = 72
        var cursor = edge
        var frames: [Frame] = []
        var bays: [Bay] = []
        var plaques: [YearPlaque] = []
        var frameIndices: [String: Int] = [:]
        frames.reserveCapacity(assets.count)
        frameIndices.reserveCapacity(assets.count)

        var year: Int?
        var pending: [Asset] = []
        var seed: UInt64 = 0
        var capacity = 0

        func hangBay() {
            guard !pending.isEmpty else { return }
            let start = frames.count
            let bay = bayFrames(pending, x: cursor, height: height, seed: seed)
            for frame in bay.frames {
                frameIndices[frame.assetID] = frames.count
                frames.append(frame)
            }
            bays.append(Bay(minX: cursor, maxX: cursor + bay.width, frameRange: start..<frames.count))
            cursor += bay.width + gap
            pending.removeAll(keepingCapacity: true)
        }

        for asset in assets where !asset.isTrashed {
            let assetYear = LocalClock.year(asset.localDate)
            if year != assetYear || pending.count == capacity {
                hangBay()
            }
            if year != assetYear {
                plaques.append(YearPlaque(year: assetYear, x: cursor + plaqueWidth / 2, firstAssetID: asset.id))
                cursor += plaqueWidth + gap
                year = assetYear
            }
            if pending.isEmpty {
                seed = layoutSeed(asset.id)
                let shape = seed % 4
                // Taller walls have room for a third row in some bays.
                capacity = shape == 0 ? 1 : 2
                if height >= 420 && shape >= 2 { capacity = 3 }
            }
            pending.append(asset)
        }
        hangBay()

        return LivePortraitWall(
            frames: frames, bays: bays, plaques: plaques,
            width: bays.last.map { $0.maxX + edge } ?? 0, frameIndices: frameIndices
        )
    }

    private static func bayFrames(
        _ assets: [Asset], x: CGFloat, height: CGFloat, seed: UInt64
    ) -> (frames: [Frame], width: CGFloat) {
        let margin = min(24, height * 0.1)
        let rowHeight = (height - 2 * margin) / CGFloat(assets.count)
        let photoSpace = rowHeight - min(28, rowHeight * 0.25)
        let maxSide = floor(photoSpace * 0.9)
        let scale = 0.8 + CGFloat((seed >> 8) % 21) / 100
        // Keep the area constant even at the widest or tallest ratio portraitSize accepts.
        let area = maxSide * maxSide / 2.5 * scale
        let alignment = 0.2 + CGFloat((seed >> 16) % 61) / 100
        let sizes = assets.map { Spells.portraitSize(ratio: $0.ratio, area: area, maxSide: maxSide) }
        let widest = sizes.map(\.width).max() ?? 0
        // Distinct centers let the wall scroll any of the stacked frames into focus.
        let stagger: CGFloat = 24
        let frames = zip(assets, sizes).enumerated().map { row, pair in
            let (asset, size) = pair
            let rect = CGRect(
                x: x + (widest - size.width) / 2 + CGFloat(row) * stagger,
                y: margin + CGFloat(row) * rowHeight + (photoSpace - size.height) * alignment,
                width: size.width, height: size.height
            )
            return Frame(assetID: asset.id, rect: rect, hangsFromRail: row == 0)
        }
        return (frames, widest + CGFloat(assets.count - 1) * stagger)
    }

    /// FNV-1a over the asset ID bytes keeps the same hang across launches.
    private static func layoutSeed(_ id: String) -> UInt64 {
        id.utf8.reduce(0xcbf29ce484222325) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
    }

    /// The frame nearest the visible center in wall coordinates, with ties going to the earlier frame.
    func frontFrame(at x: CGFloat) -> Frame? {
        frontFrameIndex(at: x).map { frames[$0] }
    }

    func frontFrameIndex(at x: CGFloat) -> Int? {
        guard !frames.isEmpty else { return nil }
        var low = 0
        var high = frames.count
        while low < high {
            let mid = low + (high - low) / 2
            if frames[mid].rect.midX < x {
                low = mid + 1
            } else {
                high = mid
            }
        }
        if low == frames.count { return low - 1 }
        if low == 0 { return 0 }
        let midpoint = (frames[low - 1].rect.midX + frames[low].rect.midX) / 2
        return x <= midpoint ? low - 1 : low
    }

    /// The frame range for bays intersecting the render window.
    func visibleFrameIndices(minX: CGFloat, maxX: CGFloat) -> Range<Int> {
        var first = 0
        var end = bays.count
        while first < end {
            let mid = first + (end - first) / 2
            if bays[mid].maxX < minX {
                first = mid + 1
            } else {
                end = mid
            }
        }
        guard first < bays.count, bays[first].minX <= maxX else { return 0..<0 }
        var last = first
        while last + 1 < bays.count, bays[last + 1].minX <= maxX { last += 1 }
        return bays[first].frameRange.lowerBound..<bays[last].frameRange.upperBound
    }

    /// The year plaque after (`forward`, toward the wall's end) or before the one at or left of `x`.
    func adjacentPlaque(at x: CGFloat, forward: Bool) -> YearPlaque? {
        guard !plaques.isEmpty else { return nil }
        let current = plaques.lastIndex { $0.x <= x } ?? 0
        let target = current + (forward ? 1 : -1)
        return plaques.indices.contains(target) ? plaques[target] : nil
    }

    /// Extra space around the wall so the scroll view can center its ends.
    func centeringInsets(viewportWidth: CGFloat) -> (leading: CGFloat, trailing: CGFloat) {
        guard let centers = centeringRange else { return (0, 0) }
        return Self.centeringInsets(centers, width: width, scale: 1, viewportWidth: viewportWidth)
    }

    private var centeringRange: ClosedRange<CGFloat>? {
        if let centerRange { return centerRange }
        guard let first = frames.first, let last = frames.last else { return nil }
        return first.rect.midX...last.rect.midX
    }

    private static func centeringInsets(
        _ centers: ClosedRange<CGFloat>, width: CGFloat, scale: CGFloat,
        viewportWidth: CGFloat
    ) -> (leading: CGFloat, trailing: CGFloat) {
        let half = viewportWidth / 2
        return (max(0, half - centers.lowerBound * scale), max(0, half - (width - centers.upperBound) * scale))
    }

    /// Offset from the start of scroll content, including the leading centering inset.
    func scrollOffset(for assetID: String, viewportWidth: CGFloat) -> CGFloat? {
        guard let index = frameIndices[assetID] else { return nil }
        let leading = centeringInsets(viewportWidth: viewportWidth).leading
        return max(0, frames[index].rect.midX + leading - viewportWidth / 2)
    }

    func neighbors(of assetID: String) -> (previous: Frame?, next: Frame?)? {
        guard let index = frameIndices[assetID] else { return nil }
        let previous = index > 0 ? frames[index - 1] : nil
        let next = index + 1 < frames.count ? frames[index + 1] : nil
        return (previous, next)
    }
}

extension LivePortraitWall {
    /// Use a custom hang with increasing frame centers and bays ordered from left to right.
    nonisolated init(
        frames: [Frame], bays: [Bay], plaques: [YearPlaque] = [], width: CGFloat,
        centerRange: ClosedRange<CGFloat>? = nil
    ) {
        let indices = Dictionary(zip(frames.map(\.assetID), frames.indices), uniquingKeysWith: { _, last in last })
        self.init(
            frames: frames, bays: bays, plaques: plaques, width: width, frameIndices: indices, centerRange: centerRange)
    }
}

nonisolated enum LivePortraits {
    enum Room: Sendable {
        case all
        case favorites
        case person(id: String, assets: [Asset])
    }

    static func assets(in room: Room, from library: [Asset]) -> [Asset] {
        switch room {
        case .all: Spells.livePortraits(library, limit: .max)
        case .favorites: Spells.livePortraits(library.filter(\.isFavorite), limit: .max)
        case .person(_, let assets): Spells.livePortraits(assets, limit: .max)
        }
    }

    static func hasFavorites(in library: [Asset]) -> Bool {
        library.contains { Spells.isLivePortrait($0) && $0.isFavorite }
    }

    /// The local day picks from all eligible favorites, or the newest 30 Live Photos. `favorites` are hearts given
    /// or taken in the app that the assets may not have yet. It sorts every Live Photo, so don't call it while drawing.
    static func todaysPortrait(liveAssets: [Asset], favorites: [String: Bool] = [:], today: Date) -> Asset? {
        let current =
            favorites.isEmpty
            ? liveAssets
            : liveAssets.map { photo in
                var photo = photo
                photo.isFavorite = favorites[photo.id] ?? photo.isFavorite
                return photo
            }
        let live = assets(in: .all, from: current)
        let hearted = live.filter(\.isFavorite)
        let candidates = hearted.isEmpty ? live.prefix(30) : hearted[...]
        guard !candidates.isEmpty else { return nil }
        let day = SpellBento.dayNumber(today: today)
        let index = ((day % candidates.count) + candidates.count) % candidates.count
        return candidates[candidates.startIndex + index]
    }

    /// The page subtitle: "86 portraits · oldest to newest", or "Maya · 214 portraits" in a person's room.
    static func subtitle(count: Int, personName: String? = nil) -> String {
        let portraits = count == 1 ? "1 portrait" : "\(count) portraits"
        guard let personName, !personName.isEmpty else { return "\(portraits) · oldest to newest" }
        return "\(personName) · \(portraits)"
    }

    /// Where Step closer shows a portrait of the given width/height ratio on a page of the given size:
    /// as large as fits beside the margins, a little above the middle so the label and Open fit under it.
    static func stepCloserRect(ratio: Double, page: CGSize) -> CGRect {
        let r = ratio.isFinite && ratio > 0 ? min(max(ratio, 0.4), 2.5) : 1
        let maxWidth = max(1, page.width - 56)
        let maxHeight = max(1, page.height * 0.58)
        var width = maxWidth
        var height = width / r
        if height > maxHeight {
            height = maxHeight
            width = height * r
        }
        let y = max(24, page.height * 0.43 - height / 2)
        return CGRect(x: (page.width - width) / 2, y: y, width: width, height: height)
    }

    static func label(for asset: Asset, locale: Locale = .current) -> String {
        let date = formattedDate(for: asset, format: "\(month: .abbreviated) \(year: .defaultDigits)", locale: locale)
        return [city(for: asset), date].compactMap { $0 }.joined(separator: " · ")
    }

    static func fullLabel(for asset: Asset, locale: Locale = .current) -> String {
        let date = formattedDate(
            for: asset, format: "\(weekday: .wide), \(month: .wide) \(day: .defaultDigits), \(year: .defaultDigits)",
            locale: locale
        )
        return [date, city(for: asset)].compactMap { $0 }.joined(separator: " · ")
    }

    private static func formattedDate(for asset: Asset, format: Date.FormatString, locale: Locale) -> String {
        let calendar = LocalClock.calendar
        return asset.localDate.formatted(
            .verbatim(
                format, locale: locale, timeZone: calendar.timeZone, calendar: calendar
            ))
    }

    private static func city(for asset: Asset) -> String? {
        guard let city = asset.city?.trimmingCharacters(in: .whitespacesAndNewlines), !city.isEmpty else { return nil }
        return city
    }
}

/// The Home tile's lenticular plate: how far it is turned, from -1 (the start of the motion) through 0 (the photo)
/// to 1 (the end). It follows the phone's side-to-side tilt, measured from the first reading, with about ±20° for the
/// full range, smoothed. When the phone has been still for a few seconds, or has no motion sensor, the plate rocks by
/// itself on a slow cycle until the phone moves again, picking up from where the rocking left it.
nonisolated struct LenticularTilt: Sendable {
    static let range = 20.0
    static let stillAfter = 3.0
    static let rockPeriod = 8.0
    static let rockAmplitude = 0.8
    /// How much the phone must turn (degrees) to count as moving again.
    static let moveThreshold = 1.0
    static let smoothing = 0.18

    private(set) var value = 0.0
    private(set) var isRocking = false
    private var reference: Double?
    private var moveAnchor = 0.0
    private var lastMove = 0.0
    private var rockStart = 0.0

    /// Feeds a sensor reading: the side-to-side angle in degrees, at a time in seconds.
    mutating func update(angle: Double, at time: Double) -> Double {
        guard angle.isFinite else { return value }
        if reference == nil {
            // After a rest, continue from where the plate stands.
            reference = angle - value * Self.range
            moveAnchor = angle
            lastMove = time
        }
        if abs(angle - moveAnchor) > Self.moveThreshold {
            moveAnchor = angle
            lastMove = time
            if isRocking {
                // Continue from the rocked position instead of jumping to the phone's.
                isRocking = false
                reference = angle - value * Self.range
            }
        }
        if !isRocking, time - lastMove >= Self.stillAfter {
            startRocking(at: time)
        }
        let target = isRocking ? rock(at: time) : Self.clamp((angle - (reference ?? angle)) / Self.range)
        return smooth(toward: target)
    }

    /// The plate stands still for a while. The phone may be held differently afterwards, so the next reading counts
    /// as the way it is held now.
    mutating func rest() { reference = nil }

    /// Advances the self-rocking when there is no sensor.
    mutating func idle(at time: Double) -> Double {
        if !isRocking { startRocking(at: time) }
        return smooth(toward: rock(at: time))
    }

    private mutating func startRocking(at time: Double) {
        isRocking = true
        // Start the swing at the plate's current position so it doesn't jump.
        let phase = asin(Self.clamp(value / Self.rockAmplitude)) / (2 * .pi) * Self.rockPeriod
        rockStart = time - phase
    }

    private func rock(at time: Double) -> Double {
        Self.rockAmplitude * sin(2 * .pi * (time - rockStart) / Self.rockPeriod)
    }

    private mutating func smooth(toward target: Double) -> Double {
        value += (target - value) * Self.smoothing
        return value
    }

    private static func clamp(_ x: Double) -> Double { min(1, max(-1, x)) }

    /// The motion frame to show for a tilt, out of `count` decoded frames; nil near level, where the photo shows.
    static func frame(for tilt: Double, count: Int) -> Int? {
        guard count > 0, tilt.isFinite, abs(tilt) >= 0.08 else { return nil }
        let t = clamp(tilt)
        return Int(((t + 1) / 2 * Double(count - 1)).rounded())
    }
}

/// Links the gallery wall to its month strip: each run of portraits from one month gets a tick on the strip, and a
/// position on the wall maps to a position on the strip (and back) by straight lines between the months' first
/// portraits. Built from the unzoomed wall; divide a zoomed wall's x by its scale first.
nonisolated struct LivePortraitScrubMap: Equatable, Sendable {
    struct Run: Equatable, Sendable {
        /// The month key (yyyymm).
        let month: Int
        /// The center of the run's first frame on the wall.
        let wallX: CGFloat
        /// The run's tick on the strip.
        let rulerX: CGFloat
        /// True for the first run of a year: its tick is taller and labeled.
        let startsYear: Bool
    }

    /// Space between month ticks on the strip, and the extra space before each new year.
    static let slot: CGFloat = 14
    static let yearGap: CGFloat = 12

    let runs: [Run]
    /// Where the strip ends: one slot past the last tick, at the last frame's center on the wall.
    let endWallX: CGFloat
    let endRulerX: CGFloat

    /// Supply assets in wall order. The layout skips trashed photos.
    init(wall: LivePortraitWall, assets: [Asset]) {
        var monthStarts: [(month: Int, wallX: CGFloat)] = []
        for (frame, asset) in zip(wall.frames, assets.lazy.filter { !$0.isTrashed }) {
            let month = LocalClock.monthKey(asset.localDate)
            guard monthStarts.last?.month != month else { continue }
            monthStarts.append((month, frame.rect.midX))
        }
        self.init(monthStarts: monthStarts, endWallX: wall.frames.last?.rect.midX ?? 0)
    }

    /// For walls with their own arrangement, supply the unzoomed position of each month in wall order.
    init(monthStarts: [(month: Int, wallX: CGFloat)], endWallX: CGFloat) {
        var runs: [Run] = []
        var rulerX: CGFloat = 0
        for (month, wallX) in monthStarts {
            let startsYear = runs.last.map { $0.month / 100 != month / 100 } ?? true
            if let last = runs.last { rulerX = last.rulerX + Self.slot + (startsYear ? Self.yearGap : 0) }
            runs.append(Run(month: month, wallX: wallX, rulerX: rulerX, startsYear: startsYear))
        }
        self.runs = runs
        self.endWallX = max(endWallX, runs.last?.wallX ?? 0)
        endRulerX = (runs.last?.rulerX ?? 0) + (runs.isEmpty ? 0 : Self.slot)
    }

    private var wallXs: [CGFloat] { runs.map(\.wallX) + [endWallX] }
    private var rulerXs: [CGFloat] { runs.map(\.rulerX) + [endRulerX] }

    /// The strip position for a (unzoomed) wall x.
    func rulerX(atWallX x: CGFloat) -> CGFloat { Self.interpolate(x, from: wallXs, to: rulerXs) }

    /// The (unzoomed) wall x for a strip position.
    func wallX(atRulerX x: CGFloat) -> CGFloat { Self.interpolate(x, from: rulerXs, to: wallXs) }

    /// The run whose month the strip position is in.
    func runIndex(atRulerX x: CGFloat) -> Int? {
        guard !runs.isEmpty else { return nil }
        return (runs.lastIndex { $0.rulerX <= x + 0.5 }) ?? 0
    }

    /// Straight lines between matching points; `xs` never decreases. A flat stretch of `xs` maps to its start.
    private static func interpolate(_ x: CGFloat, from xs: [CGFloat], to ys: [CGFloat]) -> CGFloat {
        guard let first = xs.first, let last = xs.last else { return 0 }
        if x <= first { return ys[0] }
        if x >= last { return ys[ys.count - 1] }
        var low = 0
        var high = xs.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if xs[mid] <= x { low = mid } else { high = mid }
        }
        let span = xs[high] - xs[low]
        guard span > 0 else { return ys[low] }
        return ys[low] + (ys[high] - ys[low]) * (x - xs[low]) / span
    }
}
