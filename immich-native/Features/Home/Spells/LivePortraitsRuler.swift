import SwiftUI

/// The gallery wall's month strip: a tick for every month with portraits (a taller, labeled one where a year starts)
/// slides under a fixed center marker, with the front month ("Jul 2024") above it. Scrolling the wall slides the strip
/// along with it. Dragging or flinging the strip slides the wall; both follow the finger, so later months come in
/// from the right. A tap brings the month under it to the marker.
struct LivePortraitsRuler: View {
    let map: LivePortraitScrubMap
    /// The strip position under the marker, following the wall.
    let rulerX: CGFloat
    /// Moves the wall so this strip position is under the marker.
    let scrub: (_ rulerX: CGFloat, _ animated: Bool) -> Void

    @State private var drag: (start: CGFloat, current: CGFloat)?

    private static let height: CGFloat = DialStyle.height
    private static let baseline: CGFloat = 46
    private static let slotHalf = LivePortraitScrubMap.slot / 2

    private var shown: CGFloat { drag?.current ?? rulerX }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .top) {
                ticks
                    .mask {
                        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                               .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                                       startPoint: .leading, endPoint: .trailing)
                    }
                Text(currentLabel)
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.top, 4)
                Capsule()
                    .fill(Color.white)
                    .frame(width: 2, height: 22)
                    .offset(y: Self.baseline - 22)
            }
            .frame(width: width, height: Self.height)
            .contentShape(Rectangle())
            .gesture(dragGesture)
            .simultaneousGesture(SpatialTapGesture().onEnded { tap(at: $0.location.x, width: width) })
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timeline")
        .accessibilityValue(currentLabel)
        .accessibilityHint("Swipe up or down to move a month. Drag to slide the wall.")
        .accessibilityAdjustableAction { direction in
            step(direction == .increment ? 1 : -1)
        }
    }

    private var currentIndex: Int? { map.runIndex(atRulerX: shown) }

    private var currentLabel: String {
        guard let index = currentIndex else { return "" }
        let key = map.runs[index].month
        return LocalClock.string(LocalClock.date(year: key / 100, month: key % 100), .monthYear)
    }

    private var ticks: some View {
        Canvas { context, size in
            let center = size.width / 2
            let tickColor = Tokens.textSecondary
            for run in map.runs {
                let x = center + run.rulerX - shown
                guard x > -40, x < size.width + 10 else { continue }
                let height: CGFloat = run.startsYear ? 14 : 7
                let rect = CGRect(x: x - 0.5, y: Self.baseline - height, width: run.startsYear ? 1.5 : 1, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: 0.75),
                             with: .color(run.startsYear ? Color.white.opacity(0.8) : tickColor))
                if run.startsYear {
                    let year = Text(String(run.month / 100)).font(.caption2.weight(.semibold)).foregroundStyle(tickColor)
                    context.draw(year, at: CGPoint(x: x + 4, y: Self.baseline - 16), anchor: .bottomLeading)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func clamp(_ x: CGFloat) -> CGFloat { min(max(x, 0), map.endRulerX) }

    private func year(at x: CGFloat) -> Int? { map.runIndex(atRulerX: x).map { map.runs[$0].month / 100 } }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                let start = drag?.start ?? shown
                let target = clamp(start - value.translation.width)
                if year(at: drag?.current ?? shown) != year(at: target) { Haptics.tick() }
                drag = (start, target)
                scrub(target, false)
            }
            .onEnded { value in
                let start = drag?.start ?? shown
                let current = drag?.current ?? shown
                let target = clamp(start - value.predictedEndTranslation.width)
                drag = nil
                if abs(target - current) > 1 { scrub(target, true) }
            }
    }

    /// Brings the month under the tap to the marker.
    private func tap(at x: CGFloat, width: CGFloat) {
        guard drag == nil, let index = map.runIndex(atRulerX: clamp(shown + x - width / 2) + Self.slotHalf) else { return }
        Haptics.tick()
        scrub(map.runs[index].rulerX, true)
    }

    /// Increment moves a month later.
    private func step(_ direction: Int) {
        guard let index = currentIndex else { return }
        let next = index + direction
        guard map.runs.indices.contains(next) else { return }
        scrub(map.runs[next].rulerX, false)
    }
}
