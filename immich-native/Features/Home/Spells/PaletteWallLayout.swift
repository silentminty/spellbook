import CoreGraphics
import Foundation

/// A year's painted room at 1×. Each month occupies its own section, even when it has no frames.
nonisolated struct PaletteWallLayout: Sendable {
    static let referenceHeight: CGFloat = 498
    static let plaster: [UInt32] = [0xB9AFA0, 0xCFC6B8, 0x8A8175]

    struct Section: Identifiable, Sendable {
        let id: Int
        let bay: LivePortraitWall.Bay
        let painted: SpellPalette.PaintedMonth?
        /// The photos that didn't fit, for the plaque under the last column.
        let more: More?

        struct More: Equatable, Sendable {
            let count: Int
            /// The plaque's center from the section's left edge.
            let x: CGFloat
        }

        var width: CGFloat { bay.maxX - bay.minX }
        var colors: [UInt32] { painted?.standout.colors ?? PaletteWallLayout.plaster }
    }

    struct Photo: Sendable {
        let asset: Asset
        let month: Int
        let label: String
    }

    struct PaintStop: Equatable, Sendable {
        let location: CGFloat
        let colors: [UInt32]
    }

    let year: Int
    let unit: CGFloat
    let wall: LivePortraitWall
    let sections: [Section]
    let photos: [Photo]
    let paintStops: [PaintStop]

    init(page: SpellPalette, height: CGFloat) {
        let unit = height / Self.referenceHeight
        var x: CGFloat = 0
        var sections: [Section] = []
        var frames: [LivePortraitWall.Frame] = []
        var photos: [Photo] = []
        var bays: [LivePortraitWall.Bay] = []

        for (index, month) in page.months.enumerated() {
            if case .ahead = month { break }
            let start = frames.count
            let width: CGFloat
            var painted: SpellPalette.PaintedMonth?
            var more: Section.More?
            if case .painted(let month) = month {
                painted = month
                let hung = PaletteWallPicks.photos(for: month)
                let hang = Self.hang(count: hung.count)
                width = hang.width
                if month.count > hung.count {
                    more = .init(count: month.count - hung.count, x: hang.lastColumnX * unit)
                }
                for (slot, asset) in hung.enumerated() {
                    let spot = hang.spots[slot]
                    let scaled = CGRect(
                        x: x + spot.rect.minX * unit, y: spot.rect.minY * unit,
                        width: spot.rect.width * unit, height: spot.rect.height * unit)
                    // One bay per column, so only the columns near the screen are drawn.
                    if spot.hangsFromRail {
                        let left = slot == 0 ? x : scaled.minX - 6 * unit
                        if slot > 0, let last = bays.popLast() {
                            bays.append(
                                .init(
                                    minX: last.minX, maxX: left, frameRange: last.frameRange.lowerBound..<frames.count))
                        }
                        bays.append(
                            .init(minX: left, maxX: x + width * unit, frameRange: frames.count..<frames.count + 1))
                    }
                    frames.append(.init(assetID: asset.id, rect: scaled, hangsFromRail: spot.hangsFromRail))
                    let date = LocalClock.string(asset.localDate, .dayMonth)
                    let label =
                        slot == 0
                        ? [asset.city, date].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") : date
                    photos.append(Photo(asset: asset, month: index, label: label))
                }
                if let last = bays.popLast() {
                    bays.append(
                        .init(minX: last.minX, maxX: last.maxX, frameRange: last.frameRange.lowerBound..<frames.count))
                }
            } else {
                width = 330
                bays.append(.init(minX: x, maxX: x + width * unit, frameRange: start..<start))
            }
            let end = x + width * unit
            let bay = LivePortraitWall.Bay(minX: x, maxX: end, frameRange: start..<frames.count)
            sections.append(Section(id: index, bay: bay, painted: painted, more: more))
            x = end
        }

        year = page.year
        self.unit = unit
        // The room ends at its first and last months: scroll past them only as far as centering their photos needs.
        let first = sections.first.map { Self.target(in: $0, unit: unit) } ?? 0
        let last = sections.last.map { Self.target(in: $0, unit: unit) } ?? x
        let centers = first...max(first, last, frames.last?.rect.midX ?? 0)
        wall = LivePortraitWall(frames: frames, bays: bays, width: x, centerRange: centers)
        self.sections = sections
        self.photos = photos
        paintStops = Self.paintStops(for: sections, width: x, blend: 70 * unit)
    }

    /// Where a month's frames go, in reference points from its left edge.
    struct Hang {
        struct Spot {
            let rect: CGRect
            let hangsFromRail: Bool
        }

        let spots: [Spot]
        let width: CGFloat
        let lastColumnX: CGFloat
    }

    /// Two photos, one above the other: how wide the column is and where each hangs.
    private struct Column {
        let width: CGFloat
        let top: (y: CGFloat, height: CGFloat)
        let bottom: (y: CGFloat, height: CGFloat)
    }

    private static let narrowWidths: [CGFloat] = [330, 472, 492, 614, 634]
    /// These leave room underneath: for the month's name and chip in the first two, for the plaque in the last.
    private static let short = [
        Column(width: 142, top: (36, 112), bottom: (206, 128)),
        Column(width: 118, top: (36, 150), bottom: (244, 92)),
    ]
    /// Between them nothing is painted on the wall, so photos hang almost to the floor.
    private static let tall = [
        Column(width: 150, top: (36, 150), bottom: (236, 190)),
        Column(width: 190, top: (36, 190), bottom: (278, 130)),
    ]

    /// The standout, then the rest in columns of two.
    static func hang(count: Int) -> Hang {
        var spots = [Hang.Spot(rect: CGRect(x: 42, y: 48, width: 216, height: 278), hangsFromRail: true)]
        let columns = count / 2
        var x: CGFloat = 296
        var lastColumnX: CGFloat = 150
        var right: CGFloat = 258
        for index in 0..<columns {
            let isPair = 1 + index * 2 + 1 < count
            let column =
                index < 2
                ? short[index]
                : index < columns - 1
                    ? tall[index % 2]
                    : isPair ? short[index % 2] : Column(width: 180, top: (48, 250), bottom: (0, 0))
            // The shared wall searches by center x. Stagger each pair around the column's center.
            let stagger: CGFloat = isPair ? 12 : 0
            spots.append(
                .init(
                    rect: CGRect(x: x - stagger, y: column.top.y, width: column.width, height: column.top.height),
                    hangsFromRail: true))
            if isPair {
                spots.append(
                    .init(
                        rect: CGRect(
                            x: x + stagger, y: column.bottom.y, width: column.width, height: column.bottom.height),
                        hangsFromRail: false))
            }
            lastColumnX = x + column.width / 2
            right = x + column.width
            x = right + (index == 0 ? 36 : 42)
        }
        return Hang(
            spots: spots, width: count <= 5 ? narrowWidths[max(count, 1) - 1] : right + 42, lastColumnX: lastColumnX)
    }

    private static func paintStops(for sections: [Section], width: CGFloat, blend: CGFloat) -> [PaintStop] {
        guard width > 0 else { return [] }
        return sections.enumerated().flatMap { index, section in
            let start = section.bay.minX + (index == 0 ? 0 : blend)
            let end = section.bay.maxX - (index == sections.count - 1 ? 0 : blend)
            return [
                PaintStop(location: start / width, colors: section.colors),
                PaintStop(location: end / width, colors: section.colors),
            ]
        }
    }

    func month(at x: CGFloat) -> Int? {
        (sections.first { x < $0.bay.maxX } ?? sections.last)?.id
    }

    func spotlightFrame(at x: CGFloat) -> Int? {
        guard let month = month(at: x), let nearest = wall.frontFrameIndex(at: x) else { return nil }
        let range = sections[month].bay.frameRange
        guard !range.isEmpty else { return nil }
        return min(max(nearest, range.lowerBound), range.upperBound - 1)
    }

    func target(for month: Int) -> CGFloat? {
        guard sections.indices.contains(month) else { return nil }
        return Self.target(in: sections[month], unit: unit)
    }

    private static func target(in section: Section, unit: CGFloat) -> CGFloat {
        section.bay.minX + (section.painted == nil ? section.width / 2 : 150 * unit)
    }

    /// A pulled-out month wins. The year label opens at the current month, or the last painted month of a past year.
    func entryMonth(fromFan chip: Int, today: Date) -> Int? {
        if sections.indices.contains(chip) { return chip }
        if year < LocalClock.year(today), let lastPainted = sections.last(where: { $0.painted != nil }) {
            return lastPainted.id
        }
        return sections.last?.id
    }

    /// Keep the same part of a month in front when the room changes size or the photos are rehung.
    func position(matching x: CGFloat, in previous: Self) -> CGFloat? {
        guard let month = previous.month(at: x), sections.indices.contains(month) else { return nil }
        let old = previous.sections[month]
        let new = sections[month]
        let fraction = min(max((x - old.bay.minX) / old.width, 0), 1)
        return new.bay.minX + fraction * new.width
    }
}

/// Which of a month's photos hang on the wall: more for a bigger month, favorites first, then different days.
nonisolated enum PaletteWallPicks {
    /// 5 for a quiet month, one more for every 50 photos, up to 15.
    static func count(for photos: Int) -> Int { min(photos, 5 + min(10, photos / 50)) }

    /// The standout first, then the rest from oldest to newest.
    static func photos(for month: SpellPalette.PaintedMonth) -> [Asset] {
        let standout = month.standout.asset
        let oldestFirst = Array(month.assets.reversed()).filter { $0.id != standout.id }
        let target = min(count(for: month.count) - 1, oldestFirst.count)
        guard target > 0 else { return [standout] }

        // Videos hang only when there aren't enough photos.
        let images = oldestFirst.filter(\.isImage)
        let candidates = images.count >= target ? images : oldestFirst
        var picked = Set(spread(candidates.filter(\.isFavorite), target).map(\.id))

        var days: [Int: (left: [Asset], used: Int)] = [:]
        for asset in candidates {
            let day = LocalClock.dayKey(asset.localDate)
            if picked.contains(asset.id) {
                days[day, default: ([], 0)].used += 1
            } else {
                days[day, default: ([], 0)].left.append(asset)
            }
        }
        while picked.count < target {
            let open = days.filter { !$0.value.left.isEmpty }
            guard let fewest = open.values.map(\.used).min() else { break }
            for day in spread(open.filter { $0.value.used == fewest }.keys.sorted(), target - picked.count) {
                guard var entry = days[day] else { continue }
                picked.insert(entry.left.remove(at: entry.left.count / 2).id)
                entry.used += 1
                days[day] = entry
            }
        }
        return [standout] + oldestFirst.filter { picked.contains($0.id) }
    }

    /// Up to `count` items, evenly spaced and including both ends.
    private static func spread<Item>(_ items: [Item], _ count: Int) -> [Item] {
        guard items.count > count else { return items }
        guard count > 1 else { return count == 1 ? [items[items.count / 2]] : [] }
        return (0..<count).map { items[$0 * (items.count - 1) / (count - 1)] }
    }
}
