import SwiftUI

/// A spell tile with stand-in art, for spells whose real data and action aren't built yet (Golden hour,
/// Where it began). It isn't a button, and VoiceOver reads "<name>, coming soon".
/// All motion stops under Reduce Motion.
struct StandInSpellCard: View {
    let spell: SpellID
    let size: SpellTileSize

    private var subtitle: String { SpellSubtitle.standIn(spell) }

    var body: some View {
        tile
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(spell.title), coming soon")
    }

    private var tile: some View {
        SpellCardShell(size: size, glass: false) {
            ZStack {
                StandInArt(spell: spell, size: size)
                textFade
                text
            }
        }
    }

    /// Dark gradient under the text so it stays readable over any art.
    private var textFade: some View {
        Group {
            if size == .wide {
                LinearGradient(
                    colors: [.black.opacity(0.6), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.65, y: 0.5))
            } else {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.65)], startPoint: UnitPoint(x: 0.5, y: 0.5), endPoint: .bottom)
            }
        }
        .allowsHitTesting(false)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(spell.title).font(size == .large ? .title3.weight(.heavy) : .subheadline.weight(.heavy))
                .foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.85)
            Text(subtitle).font(.caption).foregroundStyle(Tokens.textSecondary)
                .lineLimit(size == .small ? 2 : 1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: size == .wide ? .leading : .bottomLeading)
        .padding(.leading, size == .small ? 14 : 18)
        .padding(.trailing, size == .wide ? 120 : (size == .small ? 14 : 18))
        .padding(.vertical, size == .small ? 14 : 16)
    }
}

// MARK: - Art

/// Loops `content` forever: `on` goes from false to true once the view appears, and the change runs
/// with `animation` repeating. The system animates the result, so the view's body isn't rebuilt on
/// every frame. Stays at `on == false` when `still`.
private struct StandInLoop<Content: View>: View {
    let still: Bool
    let animation: Animation
    @ViewBuilder let content: (Bool) -> Content
    @State private var on = false

    var body: some View {
        content(on && !still)
            .animation(still ? nil : animation, value: on)
            .onAppear { if !still { on = true } }
            .onDisappear { on = false }
    }
}

/// A rolling skyline: two sine waves.
private nonisolated struct RidgeShape: Shape {
    /// Height of the middle line as a fraction of the tile (0 top, 1 bottom).
    var base: CGFloat
    var amplitude: CGFloat
    /// Length of one repeat in points.
    var length: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        var x: CGFloat = 0
        while x <= rect.width + 3 {
            let u = x / length * 2 * .pi
            let y = rect.height * base + amplitude * sin(u) + amplitude * 0.5 * sin(2 * u + 1.3)
            p.addLine(to: CGPoint(x: rect.minX + x, y: y))
            x += 3
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// The stand-in picture for one spell at one tile size: a full-bleed background and an object
/// about 110 pt square scaled and placed by size (trailing on large and wide, above the title on small).
private struct StandInArt: View {
    let spell: SpellID
    let size: SpellTileSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let box: CGFloat = 110

    private var scale: CGFloat {
        switch size {
        case .large: 1.15
        case .wide: 0.62
        case .small: 0.72
        }
    }

    /// Center of the object, as fractions of the tile, and for Golden hour the sun's height.
    private func focus(_ s: CGSize) -> CGPoint {
        switch size {
        case .large: CGPoint(x: s.width * 0.74, y: s.height * 0.42)
        case .wide: CGPoint(x: s.width - 70, y: s.height / 2)
        case .small: CGPoint(x: s.width / 2, y: s.height * 0.34)
        }
    }

    /// Where the Golden hour sun sits, as a fraction of the tile height. The skyline sits just below it.
    private var sunHeight: CGFloat {
        switch size {
        case .large: 0.62
        case .wide: 0.6
        case .small: 0.4
        }
    }

    var body: some View {
        GeometryReader { g in
            ZStack {
                background
                if spell == .goldenHour {
                    goldenSun.position(x: focus(g.size).x, y: g.size.height * sunHeight)
                    RidgeShape(base: sunHeight + 0.16, amplitude: 6, length: 150)
                        .fill(Color(hex: 0x1C1226))
                        .clipped()
                } else {
                    object.frame(width: Self.box, height: Self.box).scaleEffect(scale).position(focus(g.size))
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var background: some View {
        switch spell {
        case .whereItBegan:
            LinearGradient(colors: [Color(hex: 0x3A2C20), Color(hex: 0x1A120C)], startPoint: .top, endPoint: .bottom)
        case .goldenHour:
            LinearGradient(
                colors: [Color(hex: 0x2B1B3D), Color(hex: 0xD9663A), Color(hex: 0xF7B955)], startPoint: .top,
                endPoint: .bottom)
        default:
            Color.clear
        }
    }

    @ViewBuilder private var object: some View {
        switch spell {
        case .whereItBegan: print
        default: EmptyView()
        }
    }

    // Golden hour: a low sun with a soft glow that breathes.
    private var goldenSun: some View {
        StandInLoop(still: reduceMotion, animation: .easeInOut(duration: 3.5).repeatForever(autoreverses: true)) { on in
            ZStack {
                Circle().fill(
                    RadialGradient(
                        colors: [Color(hex: 0xFFD27A).opacity(0.85), .clear], center: .center, startRadius: 0,
                        endRadius: 80)
                )
                .frame(width: 160, height: 160)
                Circle().fill(
                    LinearGradient(
                        colors: [Color(hex: 0xFFE29A), Color(hex: 0xFFB347)], startPoint: .top, endPoint: .bottom)
                )
                .frame(width: 44, height: 44)
            }
            .scaleEffect(on ? 1.05 : 0.95)
        }
        .scaleEffect(size == .small ? 0.8 : 1)
    }

    // Where it began: a faded, sepia print of the first photo.
    private var print: some View {
        StandInLoop(still: reduceMotion, animation: .easeInOut(duration: 2.25).repeatForever(autoreverses: true)) {
            on in
            printStack.offset(y: on ? -3 : 3)
        }
    }

    private var printStack: some View {
        ZStack {
            Rectangle().fill(Color(hex: 0xE8DCC2).opacity(0.3)).frame(width: 78, height: 94)
                .rotationEffect(.degrees(-9)).offset(x: -8, y: 4)
            Rectangle().fill(Color(hex: 0xE8DCC2).opacity(0.88)).frame(width: 78, height: 94)
                .overlay(
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: 0xA88A62), Color(hex: 0x6B5238)], startPoint: .top,
                                endPoint: .bottom)
                        )
                        .overlay(
                            RadialGradient(
                                colors: [.clear, .black.opacity(0.45)], center: .center, startRadius: 10, endRadius: 50)
                        )
                        .padding(.init(top: 8, leading: 8, bottom: 20, trailing: 8))
                )
                .rotationEffect(.degrees(5))
                .shadow(color: .black.opacity(0.5), radius: 6, y: 4)
        }
    }
}
