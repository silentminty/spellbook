import SwiftUI

/// iPhone bottom bar: a glass dial next to a glowing search orb.
///
/// The dial lists the sections. While the All photos grid scrolls (and for a moment after)
/// it lists the zoom levels instead, so a level is one tap away mid-scroll.
struct DialBar: View {
    let sections: [AppSection]
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ZoomLevel.storageKey) private var levelRaw = ZoomLevel.months.rawValue
    @State private var phase = ZoomDialPhase()
    @GestureState private var touching = false

    /// Levels only make sense for the grid on screen.
    private var showsLevels: Bool { phase.showsLevels && router.section == .allPhotos }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                if showsLevels {
                    DialStrip(items: ZoomLevel.allCases, current: ZoomLevel(rawValue: levelRaw) ?? .months,
                              title: \.title, label: "Zoom", select: selectLevel)
                        .transition(.opacity)
                } else {
                    DialStrip(items: sections, current: router.section, title: \.dialName, label: "Sections", select: selectSection)
                        .transition(.opacity)
                }
            }
            .frame(height: 58)
            .background(Color.black.opacity(DialStyle.tintOpacity), in: Capsule())
            .liquidGlass(in: Capsule(), interactive: false)
            .overlay(Capsule().strokeBorder(.white.opacity(DialStyle.strokeOpacity), lineWidth: 1))
            .contentShape(Capsule())
            // Touching the dial keeps the levels up; @GestureState also resets if the touch is cancelled.
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($touching) { _, state, _ in state = true })
            .onChange(of: touching) { _, on in phase.touch(on) }
            .onChange(of: router.libraryScrolling, initial: true) { _, on in phase.scroll(on) }
            .task(id: phase.waitingToReturn ? phase.generation : -1) {
                guard phase.waitingToReturn else { return }
                try? await Task.sleep(for: ZoomDialPhase.lingerDelay)
                guard !Task.isCancelled else { return }
                phase.lingerExpired()
            }
            .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.28), value: showsLevels)
            SearchOrb { router.openSearch() }
        }
    }

    private func selectSection(_ s: AppSection) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.spring) { router.go(s) }
        Haptics.tick()
    }

    /// The grid anchors on its topmost visible photo when the level changes, as it does for the in-header picker.
    private func selectLevel(_ l: ZoomLevel) {
        guard l.rawValue != levelRaw else { return }
        withAnimation(Motion.snappy) { levelRaw = l.rawValue }
        Haptics.tick()
    }
}

/// Names in equal-width slots across the capsule. A twinkling star sits above the current
/// one and slides to the new one when it changes (it crossfades under Reduce Motion).
/// Tap a name or swipe to change it. One adjustable VoiceOver element.
private struct DialStrip<Item: Identifiable & Hashable>: View {
    let items: [Item]
    let current: Item
    let title: (Item) -> String
    /// VoiceOver label for the whole strip ("Sections", "Zoom").
    let label: String
    let select: (Item) -> Void
    @Environment(Ambient.self) private var ambient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let swipeThreshold: CGFloat = 28
    private let starSize: CGFloat = 12

    private var currentIndex: Int { items.firstIndex(of: current) ?? 0 }

    var body: some View {
        GeometryReader { geo in
            let slot = geo.size.width / CGFloat(max(1, items.count))
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) { ForEach(items) { name($0) } }
                star
                    .frame(width: starSize, height: starSize)
                    .offset(x: slot * (CGFloat(currentIndex) + 0.5) - starSize / 2, y: 9)
                    .animation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.snappy, value: currentIndex)
                    .allowsHitTesting(false)
            }
        }
        .simultaneousGesture(swipe)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(title(current))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(by: 1)
            case .decrement: move(by: -1)
            @unknown default: break
            }
        }
    }

    /// With Reduce Motion the star is a new view at each position, so it fades instead of sliding.
    @ViewBuilder private var star: some View {
        if reduceMotion {
            TwinkleStar(color: ambient.accent).id(currentIndex).transition(.opacity)
        } else {
            TwinkleStar(color: ambient.accent)
        }
    }

    private func name(_ item: Item) -> some View {
        let isCurrent = item == current
        return Button { select(item) } label: {
            Text(title(item))
                .font(.system(size: isCurrent ? 17 : 15, weight: isCurrent ? .heavy : .semibold))
                .foregroundStyle(.white.opacity(isCurrent ? 1 : DialStyle.dimmedNameOpacity))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, 14)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 58)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 16)
            .onEnded { v in
                guard abs(v.translation.width) > swipeThreshold, abs(v.translation.width) > abs(v.translation.height) else { return }
                move(by: v.translation.width < 0 ? 1 : -1)
            }
    }

    private func move(by offset: Int) {
        guard let next = DialSections.neighbor(of: current, offset: offset, in: items) else { return }
        select(next)
    }
}

/// Dial colors. The dark tint keeps names readable over a busy photo grid: with the tint at 55% and
/// dimmed names at 72% white, contrast is at least 4.5:1 over any backdrop up to about 75% gray
/// (3.3:1 over pure white, which the glass blur makes very unlikely); the current name is pure white.
private enum DialStyle {
    static let tintOpacity = 0.55
    static let dimmedNameOpacity = 0.72
    static let strokeOpacity = 0.2
}

private extension AppSection {
    /// Dial label: All photos reads as "Library".
    var dialName: String { self == .allPhotos ? "Library" : title }
}

/// Four-pointed star that slowly pulses; still under Reduce Motion.
private struct TwinkleStar: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lit = false

    var body: some View {
        StarShape()
            .fill(color)
            .scaleEffect(reduceMotion ? 1 : (lit ? 1.15 : 0.8))
            .opacity(reduceMotion ? 1 : (lit ? 1 : 0.75))
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { lit = true }
            }
    }
}

private nonisolated struct StarShape: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + rect.width * x / 24, y: rect.minY + rect.height * y / 24) }
        var path = Path()
        path.move(to: p(12, 1))
        path.addCurve(to: p(23, 12), control1: p(13, 8.5), control2: p(15.5, 11))
        path.addCurve(to: p(12, 23), control1: p(15.5, 13), control2: p(13, 15.5))
        path.addCurve(to: p(1, 12), control1: p(11, 15.5), control2: p(8.5, 13))
        path.addCurve(to: p(12, 1), control1: p(8.5, 11), control2: p(11, 8.5))
        path.closeSubpath()
        return path
    }
}

/// Glowing search button: thin white ring, radial gradient (white → accent → dark), dark magnifier.
struct SearchOrb: View {
    let action: () -> Void
    @Environment(Ambient.self) private var ambient

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(.white.opacity(0.55), lineWidth: 1.5)
                Circle()
                    .fill(RadialGradient(
                        stops: [
                            .init(color: .white, location: 0),
                            .init(color: ambient.accent, location: 0.55),
                            .init(color: ambient.accent.mix(with: .black, by: 0.45), location: 1),
                        ],
                        center: UnitPoint(x: 0.35, y: 0.30), startRadius: 0, endRadius: 44))
                    .frame(width: 46, height: 46)
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1A0D05))
            }
            .frame(width: 58, height: 58)
            .shadow(color: ambient.accent.opacity(0.35), radius: 10)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Search")
        .accessibilityHint("Search your library by meaning, people, places and dates")
    }
}
