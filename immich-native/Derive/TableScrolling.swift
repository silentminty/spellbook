import Foundation
import CoreGraphics

// Rules for scrolling Home's Table: when the light moves on, and where the table comes to rest.
// Everything here is pure. Spec: "Light and waking" in `docs/spells/home-table.md`.

nonisolated extension SpellTable {
    /// How far the reading height goes toward the next object before the light follows a scrolling finger:
    /// 0.5 is halfway, more is stickier.
    static let stickiness: CGFloat = 2.0 / 3
    /// How far a scroll has to mean to go before it leaves an object.
    static let smallScroll: CGFloat = 24

    /// Where a scroll that was let go comes to rest. `proposed` is where it would end by itself and `start` is
    /// where it began. A small scroll goes on to the next of `rests` (lowest first), a hard one passes several.
    static func rest(proposed: CGFloat, from start: CGFloat, in rests: [CGFloat]) -> CGFloat {
        func nearest(_ offset: CGFloat) -> CGFloat? { rests.min { abs($0 - offset) < abs($1 - offset) } }
        guard let end = nearest(proposed), let began = nearest(start) else { return proposed }
        let meant = proposed - start
        guard abs(meant) > smallScroll else { return end }
        // Never back past where it began, or stuck there.
        if meant > 0, end <= began { return rests.first { $0 > began } ?? end }
        if meant < 0, end >= began { return rests.last { $0 < began } ?? end }
        return end
    }
}

nonisolated extension SpellTable.Layout {
    /// The offsets the table may come to rest at, lowest first: the top, each object at the reading height,
    /// and the end of the page, where the "Edit" button is.
    func rests(viewport: CGFloat) -> [CGFloat] {
        let range = max(0, contentHeight(viewport: viewport) - viewport)
        guard let reading, reading.upperBound > reading.lowerBound else { return range > 0 ? [0, range] : [0] }
        let own = stops.map { ($0 - reading.lowerBound) / (reading.upperBound - reading.lowerBound) * range }
        var rests: [CGFloat] = []
        for offset in ([0, range] + own).sorted() where rests.last.map({ offset - $0 >= 1 }) ?? true { rests.append(offset) }
        return rests
    }

    /// The object that has the light at `offset`, while a finger scrolls there from `current`. The light stays
    /// on `current` until the reading height is well on its way to a neighbor, so it doesn't flicker between two.
    func awake(offset: CGFloat, viewport: CGFloat, keeping current: TableObject) -> TableObject? {
        let order = stops.indices.sorted { stops[$0] < stops[$1] }
        guard var at = order.firstIndex(where: { places[$0].object == current }) else {
            return awake(offset: offset, viewport: viewport)
        }
        let reading = readingHeight(offset: offset, viewport: viewport)
        func passed(to next: Int) -> Bool {
            let here = stops[order[at]], there = stops[order[next]]
            return (reading - here) / (there - here) > SpellTable.stickiness
        }
        while at + 1 < order.count, passed(to: at + 1) { at += 1 }
        while at > 0, passed(to: at - 1) { at -= 1 }
        return places[order[at]].object
    }
}
