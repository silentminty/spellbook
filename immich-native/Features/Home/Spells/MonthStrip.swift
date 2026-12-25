import SwiftUI

/// A month strip that slides under a fixed center marker, oldest on the left: a tick for every month, a taller, labeled
/// one where a year starts, and the current place's name above. Drag, flick or tap. Shared by Live portraits and Trips.
struct MonthStrip: View {
    let ticks: [MonthStripTick]
    let end: CGFloat
    /// The strip position under the marker.
    let position: CGFloat
    /// What is under the marker at a position.
    let label: (CGFloat) -> String
    /// Crossing from one of these to the next ticks under the finger.
    let detent: (CGFloat) -> Int?
    /// How the strip moves to a new `position`; nil jumps.
    var animation: Animation?
    /// The finger holds the strip at this position.
    let drag: (CGFloat) -> Void
    /// The finger let go; `rest` is where the fling would end.
    let release: (_ current: CGFloat, _ rest: CGFloat) -> Void
    /// A tap at this position (not limited to the strip's ends).
    let tap: (CGFloat) -> Void

    @State private var held: (start: CGFloat, current: CGFloat)?

    private static let height: CGFloat = DialStyle.height
    fileprivate static let baseline: CGFloat = 46

    private var shown: CGFloat { held?.current ?? position }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .top) {
                MonthStripTicks(ticks: ticks, shown: shown)
                    .animation(held == nil ? animation : nil, value: shown)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                .init(color: .black, location: 0.88), .init(color: .clear, location: 1),
                            ],
                            startPoint: .leading, endPoint: .trailing)
                    }
                Text(label(shown))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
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
            .simultaneousGesture(
                SpatialTapGesture().onEnded { value in
                    guard held == nil else { return }
                    tap(shown + value.location.x - width / 2)
                })
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(label(shown))
    }

    private func clamp(_ x: CGFloat) -> CGFloat { min(max(x, 0), end) }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                let start = held?.start ?? shown
                let target = clamp(start - value.translation.width)
                if detent(held?.current ?? shown) != detent(target) { Haptics.tick() }
                held = (start, target)
                drag(target)
            }
            .onEnded { value in
                let start = held?.start ?? shown
                let current = held?.current ?? shown
                held = nil
                release(current, clamp(start - value.predictedEndTranslation.width))
            }
    }
}

private struct MonthStripTicks: View, Animatable {
    let ticks: [MonthStripTick]
    var shown: CGFloat

    var animatableData: CGFloat {
        get { shown }
        set { shown = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let center = size.width / 2
            let tickColor = Tokens.textSecondary
            for tick in ticks {
                let x = center + tick.x - shown
                guard x > -40, x < size.width + 10 else { continue }
                let height: CGFloat = tick.startsYear ? 14 : 7
                let rect = CGRect(
                    x: x - 0.5, y: MonthStrip.baseline - height, width: tick.startsYear ? 1.5 : 1, height: height)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: 0.75),
                    with: .color(tick.startsYear ? Color.white.opacity(0.8) : tickColor))
                if tick.marked {
                    context.fill(
                        Path(
                            roundedRect: CGRect(x: x - 2, y: MonthStrip.baseline - 12, width: 4, height: 12),
                            cornerRadius: 2),
                        with: .color(Tokens.fallbackAccent))
                }
                if tick.startsYear {
                    let year = Text(String(tick.month / 100)).font(.caption2.weight(.semibold)).foregroundStyle(
                        tickColor)
                    context.draw(year, at: CGPoint(x: x + 4, y: MonthStrip.baseline - 16), anchor: .bottomLeading)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
