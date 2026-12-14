import SwiftUI

/// iPhone bottom bar: a glass dial of section names next to a glowing search orb.
struct DialBar: View {
    let sections: [AppSection]
    @Environment(Router.self) private var router

    var body: some View {
        HStack(spacing: 10) {
            SectionDial(sections: sections)
            SearchOrb { router.openSearch() }
        }
    }
}

/// Section names in a glass capsule. The current one sits in the middle with a
/// twinkling star; tap a name or swipe the dial to switch.
struct SectionDial: View {
    let sections: [AppSection]
    @Environment(Router.self) private var router
    @Environment(Ambient.self) private var ambient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let nameSpacing: CGFloat = 0
    private let swipeThreshold: CGFloat = 28

    private var currentIndex: Int { sections.firstIndex(of: router.section) ?? 0 }

    var body: some View {
        let current = router.section
        let before = sections.filter { idx($0) < currentIndex }
        let after = sections.filter { idx($0) > currentIndex }

        HStack(spacing: 0) {
            HStack(spacing: nameSpacing) { ForEach(before) { name($0) } }
                .frame(maxWidth: .infinity, alignment: .trailing)
            currentName(current)
            HStack(spacing: nameSpacing) { ForEach(after) { name($0) } }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 58)
        .mask(edgeFade)
        .liquidGlass(in: Capsule(), interactive: false)
        .contentShape(Capsule())
        .simultaneousGesture(swipe)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sections")
        .accessibilityValue(current.title)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(by: 1)
            case .decrement: move(by: -1)
            @unknown default: break
            }
        }
    }

    private func idx(_ s: AppSection) -> Int { sections.firstIndex(of: s) ?? 0 }

    private var edgeFade: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .black, location: 0.16),
            .init(color: .black, location: 0.84),
            .init(color: .clear, location: 1),
        ], startPoint: .leading, endPoint: .trailing)
    }

    private func name(_ s: AppSection) -> some View {
        Button { select(s) } label: {
            Text(s.dialName)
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

    private func currentName(_ s: AppSection) -> some View {
        Button { select(s) } label: {
            Text(s.dialName)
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
        guard let next = DialSections.neighbor(of: router.section, offset: offset, in: sections) else { return }
        select(next)
    }

    private func select(_ s: AppSection) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.spring) { router.go(s) }
        Haptics.tick()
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
