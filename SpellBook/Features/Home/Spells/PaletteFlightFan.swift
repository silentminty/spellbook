import SwiftUI

/// The chips on their way between the Palette tile's small fan and the page's big one.
struct PaletteFlightFan: View {
    let palette: SpellPalette
    /// The month lifted a little on the tile.
    let current: Int
    /// The chip pulled out on the page.
    let selected: Int
    /// 0 on the tile, 1 on the page.
    let spread: Double
    /// The two fans, in this view's coordinates.
    let tile: CGRect
    let page: CGRect

    static func scene(_ palette: SpellPalette, today: Date, selected: Int, session: Session) -> any TileScene {
        let current = LocalClock.monthKey(today) % 100 - 1
        return TileSceneHost { spread, tile, page in
            PaletteFlightFan(
                palette: palette, current: current, selected: selected, spread: spread, tile: tile, page: page
            )
            .environment(session)
        }
    }

    private struct Place {
        var center: CGPoint
        var size: CGSize
        var angle: Double
        var scale = 1.0
        var opacity: Double

        func moved(_ amount: Double, to end: Place) -> Place {
            func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * amount }
            return Place(
                center: CGPoint(x: mix(center.x, end.center.x), y: mix(center.y, end.center.y)),
                size: CGSize(width: mix(size.width, end.size.width), height: mix(size.height, end.size.height)),
                angle: mix(angle, end.angle), scale: mix(scale, end.scale), opacity: mix(opacity, end.opacity))
        }
    }

    var body: some View {
        let small = PaletteMiniFan.Layout(size: tile.size), big = PaletteFanLayout(width: page.width)
        let pivot = TileFlightPlace.mix(
            CGRect(origin: moved(small.pivot, by: tile.origin), size: CGSize(width: 7, height: 7)),
            CGRect(origin: moved(big.pivot, by: page.origin), size: CGSize(width: 11, height: 11)), spread)
        ZStack(alignment: .topLeading) {
            ForEach(0...PalettePageLayout.labelIndex, id: \.self) { index in
                chip(index, small: small, big: big)
                    .zIndex(index == selected && spread > 0.4 ? 3 : index == current && spread < 0.5 ? 1 : 0)
            }
            Circle()
                .fill(Color(hex: 0xEFE1C9))
                .frame(width: pivot.width, height: pivot.height)
                .overlay { Circle().strokeBorder(.black.opacity(0.55), lineWidth: 2 + spread) }
                .shadow(color: .black.opacity(0.4 * spread), radius: 3, y: 1)
                .position(pivot.origin)
                .zIndex(2)
        }
    }

    private func moved(_ point: CGPoint, by origin: CGPoint) -> CGPoint {
        CGPoint(x: point.x + origin.x, y: point.y + origin.y)
    }

    @ViewBuilder private func chip(_ index: Int, small: PaletteMiniFan.Layout, big: PaletteFanLayout) -> some View {
        let isLabel = index == PalettePageLayout.labelIndex, isLifted = index == selected
        let place = start(index, small).moved(spread, to: end(index, big))
        let month = painted(index)
        let label = (isLabel ? "Palette" : LocalClock.calendar.shortMonthSymbols[index]).uppercased()
        let year = isLabel ? palette.year : nil
        let scale = 1 + (big.scale - 1) * spread
        ZStack {
            PaletteChipView(
                label: label, colors: month?.standout.colors ?? [], year: year,
                labelTurn: abs(big.angle(for: index)) > .pi / 2 && !isLifted ? 180 * spread : 0,
                scale: scale)
            if isLifted {
                PaletteChipView(
                    label: label, colors: month?.standout.colors ?? [], year: year, photo: month?.standout.asset,
                    lifted: true, scale: scale
                )
                .opacity(TileFlightPlace.part(spread, from: 0.35, to: 0.75))
            }
        }
        .frame(width: place.size.width, height: place.size.height)
        .opacity(place.opacity)
        .scaleEffect(place.scale)
        .rotationEffect(.radians(-place.angle))
        .position(place.center)
    }

    private func start(_ index: Int, _ layout: PaletteMiniFan.Layout) -> Place {
        let pivot = moved(layout.pivot, by: tile.origin)
        guard index != PalettePageLayout.labelIndex else {
            // The tile has no such chip: it grows out of the knob.
            return Place(
                center: pivot, size: CGSize(width: layout.chipWidth, height: layout.chipWidth * 1.4), angle: 0,
                scale: 0.2, opacity: 0)
        }
        let place = layout.place(for: index, lifted: index == current)
        return Place(
            center: moved(place.center, by: tile.origin),
            size: CGSize(width: layout.chipWidth, height: layout.chipHeight), angle: layout.angle(for: index),
            scale: index == current ? PaletteMiniFan.Layout.liftedScale : 1, opacity: isAhead(index) ? 0.5 : 0.85)
    }

    private func end(_ index: Int, _ layout: PaletteFanLayout) -> Place {
        if index == selected {
            return Place(
                center: moved(layout.liftedCenter, by: page.origin),
                size: CGSize(width: layout.liftedWidth, height: layout.liftedHeight), angle: 0, opacity: 1)
        }
        return Place(
            center: moved(layout.cardCenter(for: index, spread: 1), by: page.origin),
            size: CGSize(width: layout.chipWidth, height: layout.chipHeight(for: index)),
            angle: layout.angle(for: index), opacity: isAhead(index) ? 0.5 : 0.79)
    }

    private func painted(_ index: Int) -> SpellPalette.PaintedMonth? {
        guard palette.months.indices.contains(index), case .painted(let month) = palette.months[index] else {
            return nil
        }
        return month
    }

    private func isAhead(_ index: Int) -> Bool {
        guard palette.months.indices.contains(index), case .ahead = palette.months[index] else { return false }
        return true
    }
}
