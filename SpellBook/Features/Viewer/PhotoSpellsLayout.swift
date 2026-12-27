import SwiftUI

/// Where the photo and its spells are while the spells are out.
struct PhotoSpellsLayout: Equatable {
    enum Kind { case arc, list, column }

    let kind: Kind
    /// Where the photo's frame may be.
    let photo: CGRect
    /// The room for the spells.
    let spells: CGRect

    static let orb: CGFloat = 60
    /// How much higher a spell is than its neighbor on the side of the middle.
    static let rise: CGFloat = 14
    /// From the top of the middle spell to the bottom bar.
    private static let arcHeight: CGFloat = 170
    /// How far the widest arc rises above its middle.
    private static let widestRise = rise * CGFloat(PhotoSpells.limit - 1) / 2

    /// `largeText`: names and lines would touch their neighbors in the arc.
    init(room: ViewerRoom, largeText: Bool) {
        let region = room.photoRegion(video: false)
        let barTop = room.size.height - room.bottomControls
        if room.size.width > room.size.height {
            kind = .column
            let width = region.width * 0.46
            // Beside the star, not under it: the height is scarce.
            let top = room.insets.top + ViewerRoom.headerTop + Tokens.tapTarget + 12
            spells = CGRect(x: region.maxX - width, y: top, width: width, height: max(1, barTop - 8 - top))
            photo = CGRect(
                x: region.minX, y: region.minY, width: region.width - width - ViewerRoom.gap, height: region.height)
        } else if largeText {
            kind = .list
            let height = region.height * 0.36
            photo = CGRect(x: region.minX, y: region.minY, width: region.width, height: height)
            let top = photo.maxY + ViewerRoom.gap
            spells = CGRect(x: region.minX, y: top, width: region.width, height: max(1, barTop - 8 - top))
        } else {
            kind = .arc
            let top = barTop - Self.arcHeight - Self.widestRise
            spells = CGRect(x: region.minX, y: top, width: region.width, height: barTop - top)
            photo = CGRect(
                x: region.minX + 33, y: region.minY, width: max(1, region.width - 66),
                height: max(1, top - 32 - region.minY))
        }
    }

    /// From one spell to the next. The same for any number of spells, so that swiping doesn't stretch the arc.
    static func step(in width: CGFloat) -> CGFloat { min(82, width / CGFloat(PhotoSpells.limit)) }

    /// The top middle of each spell in an arc of `count`, inside `area`. Always centered; the middle is the lowest.
    static func arc(_ count: Int, in area: CGSize) -> [CGPoint] {
        let step = step(in: area.width)
        return (0..<count).map { index in
            let side = CGFloat(index) - CGFloat(count - 1) / 2
            return CGPoint(x: area.width / 2 + side * step, y: widestRise - abs(side) * rise)
        }
    }

    /// The spell at `point` in an arc of `spells`.
    static func spell(at point: CGPoint, in spells: [PhotoSpell], area: CGSize) -> PhotoSpell? {
        let step = step(in: area.width)
        return zip(arc(spells.count, in: area), spells).first {
            abs($0.0.x - point.x) <= step / 2 && point.y >= $0.0.y
        }?.1
    }
}
