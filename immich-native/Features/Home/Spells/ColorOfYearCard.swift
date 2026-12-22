import SwiftUI

/// Palette: a small fan of month chips painted with the year's colors. It fans out when Home appears.
/// A tap opens the Palette page on the current month.
struct ColorOfYearCard: View {
    let size: SpellTileSize
    let palette: SpellPalette?
    let today: Date
    @Environment(\.castSpell) private var cast
    @Environment(\.homeAppearance) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.spellBookArt) private var bookArt
    @State private var spread = 0.0

    /// Bento shows the year's first or its count; the Book page keeps the year.
    private var subtitle: String {
        bookArt ? SpellSubtitle.colorOfYear(palette: palette, today: today) : SpellSubtitle.paletteLine(palette: palette, today: today)
    }
    private var currentMonth: Int { LocalClock.monthKey(today) % 100 - 1 }

    var body: some View {
        SpellCardShell(size: size) {
            switch size {
            case .small:
                VStack(alignment: .leading, spacing: 4) {
                    fan(CGSize(width: 150, height: 88)).frame(maxWidth: .infinity)
                    Spacer(minLength: 0)
                    titleBlock(titleFont: .subheadline)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            case .wide:
                HStack(spacing: 12) {
                    titleBlock(titleFont: .headline)
                    Spacer(minLength: 0)
                    fan(CGSize(width: 150, height: 86))
                }
                .padding(.leading, 18).padding(.trailing, 14)
            case .large:
                VStack(alignment: .leading, spacing: 6) {
                    fan(CGSize(width: 220, height: 124)).frame(maxWidth: .infinity)
                    Spacer(minLength: 0)
                    titleBlock(titleFont: .headline)
                }
                .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 14)
            }
        }
        .onTapGesture { cast(.colorOfYear) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)Palette, \(subtitle)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { cast(.colorOfYear) }
    }

    @ViewBuilder private func titleBlock(titleFont: Font) -> some View {
        if bookArt {
            // The Book page keeps its own look for now: title, then the year.
            VStack(alignment: .leading, spacing: 2) {
                Text("Palette").font(titleFont.weight(.heavy)).foregroundStyle(.white).lineLimit(1)
                Text(subtitle).font(.footnote).foregroundStyle(Tokens.textSecondary).tabular()
            }
        } else {
            // Bento: the spell's icon before the year's first (or count), then the title, like Years ago today's card.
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
    }

    /// The fan, stacked until Home's appearance plays it once: later redraws, and Reduce Motion, show it already open.
    private func fan(_ fanSize: CGSize) -> some View {
        PaletteMiniFan(page: palette, current: palette == nil ? nil : currentMonth, size: fanSize,
                       spread: reduceMotion ? 1 : spread)
            .onAppear {
                guard !reduceMotion else { return }
                if PaletteFanPlayback.shouldPlay(for: appearance) {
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
