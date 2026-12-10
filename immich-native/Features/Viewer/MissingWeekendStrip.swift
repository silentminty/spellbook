import SwiftUI

/// 5A "Missing weekend" filmstrip. Neighbours seconds apart touch; a capture
/// gap > 6 h opens a band (width grows with the gap, capped at 150 pt) labelled
/// with the dates. Dragging moves a fixed distance per item, so crossing a band
/// takes the same swipe whatever the gap.
struct MissingWeekendStrip: View {
    let assets: [Asset]
    let currentIndex: Int
    let onSelect: (Int) -> Void

    @State private var drag: CGFloat = 0
    @State private var shownIndex: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let itemW: CGFloat = 38
    static let itemH: CGFloat = 52
    static let step: CGFloat = 44   // swipe distance per item, bands included

    var body: some View {
        GeometryReader { g in
            StripContent(assets: assets, position: shownIndex - Double(drag / Self.step), width: g.size.width, current: currentIndex, onTap: onSelect)
                .frame(width: g.size.width, height: g.size.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { v in drag = v.translation.width }
                        .onEnded { v in
                            let predicted = shownIndex - Double(v.predictedEndTranslation.width / Self.step)
                            let target = min(Double(assets.count - 1), max(0, predicted.rounded()))
                            shownIndex -= Double(drag / Self.step)
                            drag = 0
                            withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.4, dampingFraction: 0.86)) { shownIndex = target }
                            if Int(target) != currentIndex { onSelect(Int(target)); Haptics.tick() }
                        }
                )
        }
        .frame(height: Self.itemH + 26)
        .onAppear { shownIndex = Double(currentIndex) }
        .onChange(of: currentIndex) { _, i in
            guard drag == 0 else { return }
            withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.45, dampingFraction: 0.86)) { shownIndex = Double(i) }
        }
        .accessibilityElement()
        .accessibilityLabel("Filmstrip")
        .accessibilityValue("Item \(currentIndex + 1) of \(assets.count)")
        .accessibilityAdjustableAction { dir in
            let n = dir == .increment ? currentIndex + 1 : currentIndex - 1
            if assets.indices.contains(n) { onSelect(n) }
        }
    }
}

private struct StripContent: View, Animatable {
    let assets: [Asset]
    var position: Double
    let width: CGFloat
    let current: Int
    let onTap: (Int) -> Void

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    private struct Item { let index: Int; let x: CGFloat }
    private struct Band { let x: CGFloat; let width: CGFloat; let label: String }

    var body: some View {
        let (items, bands) = layout()
        let offset = interpolatedX(items)
        let mid = width / 2
        ZStack(alignment: .topLeading) {
            ForEach(bands, id: \.x) { b in
                let x = b.x - offset + mid
                if x + b.width > -40 && x < width + 40 {
                    ZStack {
                        Capsule().fill(Color.white.opacity(0.06)).frame(height: 4)
                        if b.width >= 64 {
                            Text(b.label)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Tokens.textSecondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, 4)
                                .offset(y: -14)
                        }
                    }
                    .frame(width: b.width, height: MissingWeekendStrip.itemH)
                    .offset(x: x, y: 8)
                }
            }
            ForEach(items, id: \.index) { it in
                let x = it.x - offset + mid - MissingWeekendStrip.itemW / 2
                if x > -60 && x < width + 60, let a = assets[safe: it.index] {
                    let isCurrent = it.index == current
                    AssetImage(id: a.id, thumbhash: a.thumbhash, size: .thumbnail)
                        .frame(width: MissingWeekendStrip.itemW, height: MissingWeekendStrip.itemH)
                        .clipShape(RoundedRectangle(cornerRadius: isCurrent ? 7 : 3, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white, lineWidth: isCurrent ? 2 : 0))
                        .scaleEffect(isCurrent ? 1.12 : 1, anchor: .bottom)
                        .offset(x: x, y: 8)
                        .onTapGesture { onTap(it.index) }
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: width, alignment: .leading)
    }

    /// Positions for a window of ±40 items around the current position.
    private func layout() -> ([Item], [Band]) {
        guard !assets.isEmpty else { return ([], []) }
        let center = min(assets.count - 1, max(0, Int(position.rounded())))
        let lo = max(0, center - 40), hi = min(assets.count - 1, center + 40)
        var items: [Item] = []
        var bands: [Band] = []
        var x: CGFloat = 0
        for i in lo...hi {
            if i > lo {
                let a = assets[i - 1].localDate, b = assets[i].localDate
                let hours = abs(b.timeIntervalSince(a)) / 3600
                let band = CGFloat(GapBands.width(gapHours: hours))
                if band > 0 {
                    let start = x + MissingWeekendStrip.itemW / 2
                    bands.append(Band(x: start, width: band, label: GapBands.label(from: a, to: b)))
                    x += MissingWeekendStrip.itemW + band
                } else {
                    x += MissingWeekendStrip.itemW + 1
                }
            }
            items.append(Item(index: i, x: x))
        }
        return (items, bands)
    }

    private func interpolatedX(_ items: [Item]) -> CGFloat {
        guard let first = items.first else { return 0 }
        let p = min(Double(items.last!.index), max(Double(first.index), position))
        let lo = Int(p.rounded(.down)), hi = min(lo + 1, items.last!.index)
        let xl = items[lo - first.index].x, xh = items[hi - first.index].x
        return xl + (xh - xl) * CGFloat(p - Double(lo))
    }
}
