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

        for (index, month) in page.months.enumerated() {
            if case .ahead = month { break }
            let start = frames.count
            let width: CGFloat
            let painted: SpellPalette.PaintedMonth?
            if case .painted(let month) = month {
                painted = month
                let strip = PalettePageLayout.photoStrip(for: month)
                width = Self.paintedWidths[strip.count - 1]
                for (slot, asset) in strip.enumerated() {
                    var rect = Self.frameRects[slot]
                    // The shared wall searches by center x. Stagger each pair around the stack's center.
                    if slot == 1 && strip.count >= 3 || slot == 3 && strip.count == 5 { rect.origin.x -= 12 }
                    if slot == 2 || slot == 4 { rect.origin.x += 12 }
                    let scaled = CGRect(x: x + rect.minX * unit, y: rect.minY * unit,
                                        width: rect.width * unit, height: rect.height * unit)
                    frames.append(.init(assetID: asset.id, rect: scaled, hangsFromRail: slot != 2 && slot != 4))
                    let date = LocalClock.string(asset.localDate, .dayMonth)
                    let label = slot == 0 ? [asset.city, date].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") : date
                    photos.append(Photo(asset: asset, month: index, label: label))
                }
            } else {
                painted = nil
                width = 330
            }
            let end = x + width * unit
            let bay = LivePortraitWall.Bay(minX: x, maxX: end, frameRange: start..<frames.count)
            sections.append(Section(id: index, bay: bay, painted: painted))
            x = end
        }

        year = page.year
        self.unit = unit
        // The room ends at its first and last months: scroll past them only as far as centering their photos needs.
        let first = sections.first.map { Self.target(in: $0, unit: unit) } ?? 0
        let last = sections.last.map { Self.target(in: $0, unit: unit) } ?? x
        let centers = first...max(first, last, frames.last?.rect.midX ?? 0)
        wall = LivePortraitWall(frames: frames, bays: sections.map(\.bay), width: x, centerRange: centers)
        self.sections = sections
        self.photos = photos
        paintStops = Self.paintStops(for: sections, width: x, blend: 70 * unit)
    }

    private static let paintedWidths: [CGFloat] = [330, 472, 492, 614, 634]
    private static let frameRects = [
        CGRect(x: 42, y: 48, width: 216, height: 278),
        CGRect(x: 296, y: 36, width: 142, height: 112),
        CGRect(x: 296, y: 206, width: 142, height: 128),
        CGRect(x: 474, y: 36, width: 118, height: 150),
        CGRect(x: 474, y: 244, width: 118, height: 92)
    ]

    private static func paintStops(for sections: [Section], width: CGFloat, blend: CGFloat) -> [PaintStop] {
        guard width > 0 else { return [] }
        return sections.enumerated().flatMap { index, section in
            let start = section.bay.minX + (index == 0 ? 0 : blend)
            let end = section.bay.maxX - (index == sections.count - 1 ? 0 : blend)
            return [PaintStop(location: start / width, colors: section.colors),
                    PaintStop(location: end / width, colors: section.colors)]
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
