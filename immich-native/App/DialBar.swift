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
            .liquidGlass(in: Capsule(), interactive: false)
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

/// Names in a row with the current one centered under a twinkling star, the rest dimmed and
/// fading at the edges. Tap a name or swipe to change it. One adjustable VoiceOver element.
private struct DialStrip<Item: Identifiable & Hashable>: View {
    let items: [Item]
    let current: Item
    let title: (Item) -> String
    /// VoiceOver label for the whole strip ("Sections", "Zoom").
    let label: String
    let select: (Item) -> Void
    @Environment(Ambient.self) private var ambient

    private let swipeThreshold: CGFloat = 28

    private var currentIndex: Int { items.firstIndex(of: current) ?? 0 }

    var body: some View {
        let before = Array(items.prefix(currentIndex))
        let after = Array(items.dropFirst(currentIndex + 1))

        HStack(spacing: 0) {
            HStack(spacing: 0) { ForEach(before) { name($0) } }
                .frame(maxWidth: .infinity, alignment: .trailing)
            currentName
            HStack(spacing: 0) { ForEach(after) { name($0) } }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .mask(edgeFade)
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

    private var edgeFade: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .black, location: 0.16),
            .init(color: .black, location: 0.84),
            .init(color: .clear, location: 1),
        ], startPoint: .leading, endPoint: .trailing)
    }

    private func name(_ item: Item) -> some View {
        Button { select(item) } label: {
            Text(title(item))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 11)
                .frame(minWidth: 44, minHeight: 58)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var currentName: some View {
        Button { select(current) } label: {
            Text(title(current))
                .font(.system(size: 17, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.top, 8)
                .overlay(alignment: .top) {
                    TwinkleStar(color: ambient.accent)
                        .frame(width: 12, height: 12)
                        .offset(y: -4)
                }
                .padding(.horizontal, 11)
                .frame(minWidth: 44, minHeight: 58)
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
                            .init(color: ambient.accent, location: 0.48),
                            .init(color: Color(hex: 0x5A2410), location: 1),
                        ],
                        center: UnitPoint(x: 0.35, y: 0.30), startRadius: 0, endRadius: 44))
                    .frame(width: 46, height: 46)
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1A0D05))
            }
            .frame(width: 58, height: 58)
            .shadow(color: ambient.accent.opacity(0.6), radius: 13)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Search")
        .accessibilityHint("Search your library by meaning, people, places and dates")
    }
}
