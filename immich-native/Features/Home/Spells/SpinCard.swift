import SwiftUI

/// Spin's reel illustration opens the projector page.
struct SpinCard: View {
    let size: SpellTileSize
    let preview: Spells.SpinDay?
    let yearRange: ClosedRange<Int>
    @Environment(\.castSpell) private var castSpell

    @State private var year = 0
    @State private var month = 1
    @State private var day = 1

    private var months: [String] { LocalClock.calendar.shortMonthSymbols }
    private var years: [Int] { Array(yearRange) }

    var body: some View {
        Button { castSpell(.spin) } label: {
            SpellCardShell(size: size) {
                switch size {
                case .large:
                    VStack(alignment: .leading, spacing: 10) {
                        titleBlock.padding(.top, size.chipClearance)
                        Spacer(minLength: 0)
                        reels(width: 88, height: 80, spacing: 8, big: true).frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 14)
                case .wide:
                    HStack(spacing: 12) {
                        titleBlock
                        Spacer(minLength: 0)
                        reels(width: 54, height: 62, spacing: 6)
                    }
                    .padding(.leading, 18).padding(.trailing, 14)
                case .small:
                    VStack(alignment: .leading, spacing: 0) {
                        titleBlock
                        Spacer(minLength: 6)
                        reels(width: 40, height: 56, spacing: 4).frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(10)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)Spin: \(SpellSubtitle.spin.lowercased())")
        .accessibilityAddTraits(.isButton)
        .onAppear { if year == 0 { show(preview) } }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Spin").font(.headline.weight(.heavy)).foregroundStyle(.white)
            Text(SpellSubtitle.spin).font(.footnote).foregroundStyle(Tokens.textSecondary)
                .lineLimit(size == .wide ? 2 : 1).minimumScaleFactor(0.8)
        }
    }

    private func reels(width: CGFloat, height: CGFloat, spacing: CGFloat, big: Bool = false) -> some View {
        HStack(spacing: spacing) {
            Reel(items: years.map(String.init), index: years.firstIndex(of: year) ?? 0, width: width, height: height, big: big)
            Reel(items: months, index: month - 1, width: width, height: height, big: big)
            Reel(items: (1...31).map(String.init), index: day - 1, width: width, height: height, big: big)
        }
    }

    private func show(_ d: Spells.SpinDay?) {
        let date = d?.date ?? LocalClock.calendar.startOfDay(for: SpellDeckView.today())
        let c = LocalClock.calendar.dateComponents([.year, .month, .day], from: date)
        year = c.year ?? yearRange.upperBound
        month = c.month ?? 1
        day = c.day ?? 1
    }
}

/// One reel: the current value with its neighbors above and below, dimmed.
private struct Reel: View {
    let items: [String]
    let index: Int
    var width: CGFloat = 54
    var height: CGFloat = 62
    /// The large tile's reels use bigger type.
    var big = false

    var body: some View {
        VStack(spacing: 2) {
            Text(item(index - 1)).font(big ? .footnote : .caption2).foregroundStyle(Color.white.opacity(0.35)).blur(radius: 0.6)
            Text(item(index)).font((big ? Font.title2 : .headline).weight(.heavy)).foregroundStyle(.white)
                .contentTransition(.numericText())
            Text(item(index + 1)).font(big ? .footnote : .caption2).foregroundStyle(Color.white.opacity(0.35)).blur(radius: 0.6)
        }
        .tabular()
        .lineLimit(1).minimumScaleFactor(0.6)
        // The reel is a fixed-size picture, so its type stays at the default sizes.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .frame(width: width, height: height)
        .background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func item(_ i: Int) -> String {
        guard !items.isEmpty else { return "" }
        return items[((i % items.count) + items.count) % items.count]
    }
}
