import SwiftUI

struct PaletteFan: View {
    let page: SpellPalette
    let selected: Int
    var flightAnchor: PhotoFlightAnchor?
    let select: (Int) -> Void

    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var chips
    @State private var width: CGFloat = 288
    @State private var spread = 0.0

    private let paper = Color(hex: 0xEFE1C9)

    var body: some View {
        let layout = PaletteFanLayout(width: width)
        ZStack(alignment: .topLeading) {
            ZStack {
                ForEach(0...PalettePageLayout.labelIndex, id: \.self) { index in
                    if index != selected {
                        restingChip(index, layout: layout)
                    }
                }
                Circle()
                    .fill(paper)
                    .frame(width: 11, height: 11)
                    .overlay { Circle().strokeBorder(.black.opacity(0.55), lineWidth: 3) }
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                    .position(layout.pivot)
                liftedChip(layout)
            }
            // The chips are on their way from or to the Home tile.
            .opacity(isAway ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            ForEach(0...PalettePageLayout.labelIndex, id: \.self) { index in
                touchTarget(index, layout: layout)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: layout.height)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .background { if let flightAnchor { PhotoFlightAnchorView(anchor: flightAnchor) } }
        .onAppear {
            guard spread == 0 else { return }
            // They arrive fanned out.
            if isAway { spread = 1; return }
            withAnimation(reduceMotion ? nil : Motion.spring) { spread = 1 }
        }
    }

    private var isAway: Bool { flightAnchor != nil && router.tileSceneAway == .colorOfYear }

    private func restingChip(_ index: Int, layout: PaletteFanLayout) -> some View {
        let angle = layout.angle(for: index)
        let currentSpread = reduceMotion ? 1 : spread
        return matchedChip(index) {
            chip(index, flipped: abs(angle) > .pi / 2)
                .frame(width: layout.chipWidth, height: layout.chipHeight(for: index))
        }
        .rotationEffect(.radians(-angle * currentSpread))
        .position(layout.cardCenter(for: index, spread: currentSpread))
        .opacity(isAhead(index) ? 0.50 : 0.79)
    }

    private func liftedChip(_ layout: PaletteFanLayout) -> some View {
        matchedChip(selected) {
            chip(selected, lifted: true)
                .frame(width: layout.liftedWidth, height: layout.liftedHeight)
        }
        .position(layout.liftedCenter)
        .id(selected)
    }

    @ViewBuilder
    private func matchedChip<Content: View>(_ index: Int, @ViewBuilder content: () -> Content) -> some View {
        if reduceMotion {
            content().transition(.opacity)
        } else {
            content().matchedGeometryEffect(id: index, in: chips).transition(.opacity)
        }
    }

    private func chip(_ index: Int, lifted: Bool = false, flipped: Bool = false) -> PaletteChipView {
        let month = paintedMonth(index)
        let isLabel = index == PalettePageLayout.labelIndex
        let label = isLabel ? "Palette" : LocalClock.calendar.shortMonthSymbols[index]
        return PaletteChipView(
            label: label.uppercased(), colors: month?.standout.colors ?? [],
            year: isLabel ? page.year : nil, photo: lifted ? month?.standout.asset : nil,
            lifted: lifted, flipped: flipped, scale: PaletteFanLayout(width: width).scale)
    }

    @ViewBuilder
    private func touchTarget(_ index: Int, layout: PaletteFanLayout) -> some View {
        let isSelected = index == selected
        let label = accessibilityLabel(index)
        if isAhead(index) {
            Color.clear
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .accessibilityRepresentation { Text(label) }
                .position(layout.tip(for: index))
                .allowsHitTesting(false)
        } else if isSelected {
            Button {
                select(index)
            } label: {
                Color.clear
                    .frame(width: layout.liftedWidth, height: layout.liftedHeight)
                    .contentShape(.interaction, Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isSelected)
            .position(layout.liftedCenter)
        } else {
            // The whole chip takes the tap, rotated with it. Targets are stacked in the same order
            // as the chips, so where chips overlap the one on top wins.
            let currentSpread = reduceMotion ? 1 : spread
            Button {
                select(index)
            } label: {
                Color.clear
                    .frame(width: max(layout.chipWidth, Tokens.tapTarget), height: layout.chipHeight(for: index))
                    .contentShape(.interaction, Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .rotationEffect(.radians(-layout.angle(for: index) * currentSpread))
            .position(layout.cardCenter(for: index, spread: currentSpread))
        }
    }

    private func paintedMonth(_ index: Int) -> SpellPalette.PaintedMonth? {
        guard page.months.indices.contains(index), case .painted(let month) = page.months[index] else { return nil }
        return month
    }

    private func isAhead(_ index: Int) -> Bool {
        guard page.months.indices.contains(index), case .ahead = page.months[index] else { return false }
        return true
    }

    private func accessibilityLabel(_ index: Int) -> String {
        guard index != PalettePageLayout.labelIndex else { return "\(page.year) in numbers" }
        let month = LocalClock.calendar.monthSymbols[index]
        if isAhead(index) { return "\(month), not yet" }
        if let painted = paintedMonth(index) { return "\(month), \(palettePhotoCount(painted.count))" }
        return "\(month), no photos"
    }
}

/// The paint bands and paper strip are shared by the fan and the chip pulled out of it.
struct PaletteChipView: View {
    let label: String
    let colors: [UInt32]
    var year: Int?
    var photo: Asset?
    var lifted = false
    var flipped = false
    /// How far the label is turned, in degrees.
    var labelTurn: Double?
    /// The fan's own scale, for the lettering.
    var scale: CGFloat = 1

    @State private var loadedPhotoID: String?

    private let paper = Color(hex: 0xEFE1C9)
    private let ink = Color(hex: 0x2A241B)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: lifted ? 10 : 6)
        VStack(spacing: 0) {
            face
            Text(verbatim: label)
                .font(.system(size: (lifted ? 12 : 9) * scale, weight: .bold, design: .monospaced))
                .tracking(lifted ? 1.6 : 0.2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .rotationEffect(.degrees(labelTurn ?? (flipped ? 180 : 0)))
                .frame(maxWidth: .infinity)
                .frame(height: (lifted ? 26 : 19) * scale)
                .background(paper)
        }
        .foregroundStyle(ink)
        .clipShape(shape)
        .overlay { shape.strokeBorder(ink.opacity(0.25), lineWidth: 1) }
        .shadow(color: .black.opacity(lifted ? 0.4 : 0.2), radius: lifted ? 10 : 3, y: 2)
    }

    private var face: some View {
        ZStack {
            if let year {
                paper
                Text(verbatim: String(year))
                    .font(.system(size: (lifted ? 27 : 15) * scale, weight: .light, design: .monospaced))
                    .fixedSize()
                    .rotationEffect(.degrees(flipped ? 90 : -90))
            } else if colors.isEmpty {
                paper
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(colors.enumerated()), id: \.offset) { _, rgb in Color(hex: rgb) }
                }
            }

            if let photo {
                AssetImage(
                    id: photo.id, thumbhash: photo.thumbhash, size: scale > 1 ? .preview : .thumbnail,
                    progressive: true
                ) { _ in
                    withAnimation(Motion.fade) { loadedPhotoID = photo.id }
                }
                .opacity(photo.thumbhash != nil || loadedPhotoID == photo.id ? 1 : 0)
                .transition(.opacity)
            }
        }
    }
}
