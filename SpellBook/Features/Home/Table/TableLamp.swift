import SwiftUI

/// The lamp over the table. It changes on every frame while the table scrolls, so each view reads only its own
/// part: the light its place, and an object its own level.
@Observable final class TableLamp {
    /// How much light one object gets, 0 to 1.
    @Observable final class Level {
        fileprivate(set) var light = 0.0
    }

    /// The middle of the light, in the table's points. Nil on an empty table.
    private(set) var place: CGPoint?
    @ObservationIgnored private var levels: [TableObject: Level] = [:]

    func level(of object: TableObject) -> Level {
        if let level = levels[object] { return level }
        let level = Level()
        levels[object] = level
        return level
    }

    /// Only TableLampLight reads the position and only TableLit reads a level.
    func shine(_ layout: SpellTable.Layout, at point: CGPoint) {
        if place != point { place = point }
        for item in layout.places {
            let level = level(of: item.object)
            let light = PadTable.light(point, on: item, scale: layout.scale)
            if light != level.light { level.light = light }
        }
    }

    func shine(_ turns: SpellTable.Turns, at offset: CGFloat) {
        let place = turns.lamp(at: offset)
        if place != self.place { self.place = place }
        for turn in turns.turns {
            let level = level(of: turn.object), light = turns.light(on: turn.object, at: offset)
            // Most objects stay in the dark, and those don't update.
            if light != level.light { level.light = light }
        }
    }
}

/// The warm light on the table.
struct TableLampLight: View {
    let lamp: TableLamp
    let scale: CGFloat
    var stationary = false

    var body: some View {
        if let place = lamp.place {
            let radius = (stationary ? 520 : 380) * scale
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: Color(hex: 0xFFC484, opacity: 0.62), location: 0),
                            .init(color: Color(hex: 0xEC8C6E, opacity: 0.26), location: 0.48),
                            .init(color: Color(hex: 0x966EAA, opacity: 0), location: 1),
                        ],
                        center: .center, startRadius: 0, endRadius: radius)
                )
                .frame(width: radius * 2, height: radius * 2)
                .position(place)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// An object as bright as the lamp makes it, and up to 1.05 as big.
struct TableLit: ViewModifier {
    let level: TableLamp.Level
    /// Fully lit wherever the lamp is, and at its own size: in the hand, and while the table is edited.
    let bright: Bool
    let grows: Bool

    /// What an object in the dark keeps of its own brightness.
    private static let dark = 0.66

    func body(content: Content) -> some View {
        content
            .scaleEffect(bright || !grows ? 1 : 1 + 0.05 * level.light)
            .colorMultiply(bright ? .white : Color(white: Self.dark + (1 - Self.dark) * level.light))
            .animation(Motion.fade, value: bright)
    }
}
