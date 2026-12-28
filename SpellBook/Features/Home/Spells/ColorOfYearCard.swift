import SwiftUI

/// Palette: a small fan of month chips painted with the year's colors. It fans out when Home appears.
/// A tap opens the Palette page on the current month.
struct ColorOfYearCard: View {
    let size: SpellTileSize
    let palette: SpellPalette?
    let today: Date
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.homeAppearance) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.spellTileFills) private var fills
    @Environment(\.padHoleObject) private var padHoleObject
    @State private var spread = 0.0
    @State private var tile = SpellTile()

    private var subtitle: String { SpellSubtitle.paletteLine(palette: palette, today: today) }
    private var currentMonth: Int { LocalClock.monthKey(today) % 100 - 1 }

    var body: some View {
        SpellCardShell(size: size) {
            if fills {
                // The fan grows with a big spot, and sits in the middle of what the title leaves.
                GeometryReader { geometry in art(scale: PadBento.artScale(size, in: geometry.size)) }
            } else {
                art(scale: 1)
            }
        }
        .spellTile(tile, of: .colorOfYear, isWhole: false)
        .onTapGesture(perform: open)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Palette, \(subtitle)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
    }

    @ViewBuilder private func art(scale: CGFloat) -> some View {
        switch size {
        case .small:
            VStack(alignment: .leading, spacing: 4) {
                if fills { Spacer(minLength: 0) }
                fan(CGSize(width: 150, height: 88), scale: scale).frame(maxWidth: .infinity)
                Spacer(minLength: 0)
                titleBlock(titleFont: .subheadline)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
        case .wide:
            HStack(spacing: 12) {
                titleBlock(titleFont: .headline)
                Spacer(minLength: 0)
                fan(CGSize(width: 150, height: 86), scale: scale)
            }
            .padding(.leading, 18).padding(.trailing, 14)
            .frame(maxHeight: .infinity)
        case .large:
            VStack(alignment: .leading, spacing: 6) {
                if fills { Spacer(minLength: 0) }
                fan(CGSize(width: 220, height: 124), scale: scale).frame(maxWidth: .infinity)
                Spacer(minLength: 0)
                titleBlock(titleFont: .headline)
            }
            .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 14)
        }
    }

    private func open() {
        router.open(outOf: padHoleObject) {
            SpellCaster.openPalette(palette, today: today, from: tile, session: session, router: router)
        }
    }

    /// The spell's icon before this year's count, then the title, like Years ago today's card.
    private func titleBlock(titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label {
                Text(subtitle).tabular()
            } icon: {
                Image(systemName: SpellLore.emblem(.colorOfYear))
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            .lineLimit(1)
            Text("Palette").font(titleFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white).lineLimit(1)
        }
    }

    /// The fan, stacked until Home's appearance plays it once: later redraws, and Reduce Motion, show it already open.
    private func fan(_ fanSize: CGSize, scale: CGFloat) -> some View {
        PaletteMiniFan(
            page: palette, current: palette == nil ? nil : currentMonth, size: fanSize,
            spread: reduceMotion ? 1 : spread
        )
        .scaleEffect(scale)
        .frame(width: fanSize.width * scale, height: fanSize.height * scale)
        // The chips are on their way to the page or back.
        .opacity(router.tileSceneAway == .colorOfYear ? 0 : 1)
        .background { PhotoFlightAnchorView(anchor: tile.anchor) }
        .onAppear {
            guard !reduceMotion else { return }
            if router.tileSceneAway == .colorOfYear {
                // They come back fanned out.
                _ = PaletteFanPlayback.shouldPlay(for: appearance)
                spread = 1
            } else if PaletteFanPlayback.shouldPlay(for: appearance) {
                spread = 0
                withAnimation(Motion.spring.delay(0.1)) { spread = 1 }
            } else {
                spread = 1
            }
        }
    }
}

/// Remembers which Home appearance already played the fan-out, so scrolling or switching layouts doesn't replay it.
@MainActor enum PaletteFanPlayback {
    private static var played = -1

    static func shouldPlay(for appearance: Int) -> Bool {
        guard played != appearance else { return false }
        played = appearance
        return true
    }
}

private struct HomeAppearanceKey: EnvironmentKey { static let defaultValue = 0 }

extension EnvironmentValues {
    /// Counts how many times Home has appeared; the deck bumps it so once-per-appearance animations know when to run again.
    var homeAppearance: Int {
        get { self[HomeAppearanceKey.self] }
        set { self[HomeAppearanceKey.self] = newValue }
    }
}
