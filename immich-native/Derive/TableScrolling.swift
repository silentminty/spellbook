import Foundation
import CoreGraphics

// Rules for scrolling Home's Table under its lamp: which object has the light, how bright each one is, and where
// the table comes to rest. Everything here is pure. Spec: "Light and waking" in `docs/spells/home-table.md`.

nonisolated extension SpellTable {
    /// How far down the screen the lamp hangs, as a part of its height.
    static let lampHeight: CGFloat = 0.4
    /// From this speed on, in points a millisecond, a flick glides past objects.
    static let hardFlick: CGFloat = 2.5
    /// How long a hard flick keeps its speed, in milliseconds: it glides that far.
    static let glide: CGFloat = 250
    /// Slower than this, in points a millisecond, the table was let go rather than swiped.
    static let stillFinger: CGFloat = 0.12
    /// How far a slow drag has to go before it leaves an object.
    static let smallScroll: CGFloat = 24
    /// How far the table goes toward the next object before that one counts as having the light, for the tick:
    /// 0.5 is halfway, more is stickier.
    static let stickiness: CGFloat = 2.0 / 3
    /// How little light an awake object has left when it falls asleep.
    static let sleepsBelow = 0.45

    /// Each object's turn under the lamp, on a screen of a certain height.
    struct Turns: Equatable, Sendable {
        struct Turn: Equatable, Sendable {
            let object: TableObject
            let center: CGPoint
            /// The scroll offset that has the object under the lamp.
            let offset: CGFloat
        }

        /// From the top of the page to its end.
        let turns: [Turn]
        /// How far the page scrolls.
        let range: CGFloat
        /// This close to a turn it counts as reached.
        let near: CGFloat

        init(_ layout: Layout, viewport: CGFloat) {
            let lamp = SpellTable.lampHeight * viewport
            let order = layout.places.sorted { $0.center.y < $1.center.y }
            // Objects at one height take turns, all while they are on the screen.
            let gap = min(60 * layout.scale, 0.75 * lamp / CGFloat(max(1, order.count - 1)))
            var offsets: [CGFloat] = []
            for place in order {
                if let last = offsets.last {
                    offsets.append(max(last + gap, place.center.y - lamp))
                } else {
                    // The top of the page is the first object's turn, unless that was put far down.
                    offsets.append(place.center.y <= 0.75 * viewport ? 0 : place.center.y - lamp)
                }
            }
            let last = offsets.last ?? 0
            range = max(0, layout.editCenter + SpellTable.footer - viewport, last)
            // The end of the page is the last object's turn when that is only a little further.
            if offsets.count > 1, range - last < SpellTable.step / 2 * layout.scale,
                order[order.count - 1].center.y - range > lamp / 2
            {
                offsets[offsets.count - 1] = range
            }
            turns = zip(order, offsets).map { Turn(object: $0.object, center: $0.center, offset: $1) }
            near = SpellTable.step * 0.04 * layout.scale
        }

        /// The object nearest its turn. Nil on an empty table.
        func object(at offset: CGFloat) -> TableObject? { nearest(offset).map { turns[$0].object } }

        /// The same while the table moves on from `current`, which keeps the light until the table is well on
        /// its way to a neighbor. So a finger that hesitates between two doesn't tick back and forth.
        func object(at offset: CGFloat, keeping current: TableObject) -> TableObject? {
            guard var at = turns.firstIndex(where: { $0.object == current }) else { return object(at: offset) }
            func passed(to next: Int) -> Bool {
                (offset - turns[at].offset) / (turns[next].offset - turns[at].offset) > SpellTable.stickiness
            }
            while at + 1 < turns.count, passed(to: at + 1) { at += 1 }
            while at > 0, passed(to: at - 1) { at -= 1 }
            return turns[at].object
        }

        /// How much light an object gets, from 0 to 1. It fades toward the next object's turn, however far away
        /// that is, so the light is never lost between two.
        func light(on object: TableObject, at offset: CGFloat) -> Double {
            guard let index = turns.firstIndex(where: { $0.object == object }) else { return 0 }
            let own = turns[index].offset
            let next = offset > own ? index + 1 : index - 1
            // Before the first turn and after the last one nobody else is near.
            guard offset != own, turns.indices.contains(next) else { return 1 }
            return Self.smooth(1 - (offset - own) / (turns[next].offset - own))
        }

        /// Where the lamp is over the table: at its place on the screen as far as the page lets it, and moving
        /// sideways from one object to the next. Nil on an empty table.
        func lamp(at offset: CGFloat) -> CGPoint? {
            guard let first = turns.first, let last = turns.last else { return nil }
            guard offset > first.offset else { return first.center }
            guard let next = turns.firstIndex(where: { $0.offset > offset }), next > 0 else { return last.center }
            let from = turns[next - 1], to = turns[next]
            let part = (offset - from.offset) / (to.offset - from.offset)
            return CGPoint(
                x: from.center.x + (to.center.x - from.center.x) * CGFloat(Self.smooth(part)),
                y: from.center.y + (to.center.y - from.center.y) * part)
        }

        /// Where the table may rest: at each turn, at the top and at the end, where the "Edit" button is.
        var rests: [CGFloat] {
            var rests: [CGFloat] = []
            for offset in ([0] + turns.map(\.offset) + [range]).sorted()
            where rests.last.map({ offset - $0 >= 1 }) ?? true {
                rests.append(offset)
            }
            return rests
        }

        /// Where the table comes to rest when it is let go at `offset`, dragged there from `start`, with `velocity`
        /// in points a millisecond (more than 0 is further down the page).
        ///
        /// A swipe goes to the next object seen from where it was let go, so that none is skipped. Only a
        /// hard flick glides past several.
        func rest(from start: CGFloat, letGoAt offset: CGFloat, velocity: CGFloat) -> CGFloat {
            let rests = rests
            guard offset > 0 else { return 0 }
            guard offset < range else { return range }
            func nearest(_ offset: CGFloat) -> CGFloat { rests.min { abs($0 - offset) < abs($1 - offset) } ?? offset }
            /// The first one beyond `offset`. One that is as good as reached doesn't count.
            func next(_ offset: CGFloat, down: Bool) -> CGFloat {
                down ? rests.first { $0 > offset + near } ?? range : rests.last { $0 < offset - near } ?? 0
            }
            let moved = offset - start
            if abs(velocity) >= SpellTable.hardFlick {
                let glided = nearest(offset + velocity * SpellTable.glide), least = next(offset, down: velocity > 0)
                return velocity > 0 ? max(glided, least) : min(glided, least)
            }
            if abs(velocity) > SpellTable.stillFinger { return next(offset, down: velocity > 0) }
            if abs(moved) > SpellTable.smallScroll, nearest(offset) == nearest(start) {
                return next(nearest(start), down: moved > 0)
            }
            return nearest(offset)
        }

        private func nearest(_ offset: CGFloat) -> Int? {
            turns.indices.min { abs(turns[$0].offset - offset) < abs(turns[$1].offset - offset) }
        }

        private static func smooth(_ part: CGFloat) -> Double {
            let part = Double(min(1, max(0, part)))
            return part * part * (3 - 2 * part)
        }
    }
}

nonisolated extension SpellTable.Layout {
    func turns(viewport: CGFloat) -> SpellTable.Turns { SpellTable.Turns(self, viewport: viewport) }
}
