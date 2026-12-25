import SwiftUI

/// 5A "Missing weekend" filmstrip, sized to sit inside the viewer's glass bar.
/// Neighbors seconds apart touch; a capture gap > 6 h opens a band (width grows
/// with the gap, capped at 150 pt) labeled with the dates. Dragging moves a fixed
/// distance per item, so crossing a band takes the same swipe whatever the gap.
/// The edges fade out so the strip melts into the glass around it.
struct MissingWeekendStrip: View {
    let photos: ViewerPhotos
    let currentIndex: Int
    let onSelect: (Int) -> Void

    @State private var drag: CGFloat = 0
    @State private var shownIndex: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let itemW: CGFloat = 26
    static let itemH: CGFloat = 36
    static let height: CGFloat = 44
    static let step: CGFloat = 32  // swipe distance per item, bands included

    var body: some View {
        GeometryReader { g in
            StripContent(
                photos: photos, position: shownIndex - Double(drag / Self.step), width: g.size.width,
                current: currentIndex, onTap: onSelect
            )
            .frame(width: g.size.width, height: g.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { v in drag = v.translation.width }
                    .onEnded { v in
                        let predicted = shownIndex - Double(v.predictedEndTranslation.width / Self.step)
                        let target = min(Double(photos.count - 1), max(0, predicted.rounded()))
                        shownIndex -= Double(drag / Self.step)
                        drag = 0
                        withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.4, dampingFraction: 0.86)) {
                            shownIndex = target
                        }
                        if Int(target) != currentIndex { onSelect(Int(target)); Haptics.tick() }
                    }
            )
        }
        .frame(height: Self.height)
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                    .init(color: .black, location: 0.9), .init(color: .clear, location: 1),
                ],
                startPoint: .leading, endPoint: .trailing)
        }
        .onAppear { shownIndex = Double(currentIndex) }
        .onChange(of: currentIndex) { _, i in
            guard drag == 0 else { return }
            withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.45, dampingFraction: 0.86)) {
                shownIndex = Double(i)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Filmstrip")
        .accessibilityValue("Item \(currentIndex + 1) of \(photos.count)")
        .accessibilityAdjustableAction { dir in
            let n = dir == .increment ? currentIndex + 1 : currentIndex - 1
            if (0..<photos.count).contains(n) { onSelect(n) }
        }
    }
}

private struct StripContent: View, Animatable {
    let photos: ViewerPhotos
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
        let top = (MissingWeekendStrip.height - MissingWeekendStrip.itemH) / 2
        ZStack(alignment: .topLeading) {
            ForEach(bands, id: \.x) { b in
                let x = b.x - offset + mid
                if x + b.width > -40 && x < width + 40 {
                    ZStack {
                        if b.width >= 64 {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.white.opacity(0.05))
                                .padding(.horizontal, 4)
                            Text(b.label.replacingOccurrences(of: " · ", with: "\n"))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Tokens.textSecondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.75)
                                .padding(.horizontal, 7)
                        } else {
                            Capsule().fill(Color.white.opacity(0.12)).frame(width: max(4, b.width - 12), height: 2)
                        }
                    }
                    .frame(width: b.width, height: MissingWeekendStrip.itemH)
                    .offset(x: x, y: top)
                }
            }
            ForEach(items, id: \.index) { it in
                let x = it.x - offset + mid - MissingWeekendStrip.itemW / 2
                if x > -60 && x < width + 60, let a = photos[safe: it.index] {
                    let isCurrent = it.index == current
                    AssetImage(id: a.id, thumbhash: a.thumbhash, size: .thumbnail)
                        .frame(width: MissingWeekendStrip.itemW, height: MissingWeekendStrip.itemH)
                        .clipShape(RoundedRectangle(cornerRadius: isCurrent ? 6 : 2.5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(
                                .white, lineWidth: isCurrent ? 1.5 : 0)
                        )
                        .scaleEffect(isCurrent ? 1.1 : 1)
                        .offset(x: x, y: top)
                        .onTapGesture { onTap(it.index) }
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: width, alignment: .leading)
    }

    /// Positions for a window of ±40 items around the current position.
    private func layout() -> ([Item], [Band]) {
        guard !photos.isEmpty else { return ([], []) }
        let center = min(photos.count - 1, max(0, Int(position.rounded())))
        let lo = max(0, center - 40), hi = min(photos.count - 1, center + 40)
        var items: [Item] = []
        var bands: [Band] = []
        var x: CGFloat = 0
        let dates = photos[lo..<hi + 1].map(\.localDate)
        for i in lo...hi {
            if i > lo {
                let a = dates[i - 1 - lo], b = dates[i - lo]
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
