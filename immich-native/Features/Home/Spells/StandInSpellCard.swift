import SwiftUI

/// A spell tile with stand-in art, for spells whose real data and action aren't built yet
/// (Silver, Passport, One impossible day, Wide world, Golden hour, Where it began).
/// Passport opens Places and One impossible day opens its screen. The others do nothing yet:
/// they aren't buttons, and VoiceOver reads "<name>, coming soon".
/// All motion stops under Reduce Motion.
struct StandInSpellCard: View {
    let spell: SpellID
    let size: SpellTileSize
    @Environment(Router.self) private var router

    private var subtitle: String {
        switch spell {
        case .silver: "Your favorites, in silver"
        case .passport: "Stamps from the places you've been"
        case .impossibleDay: "Two places, one day"
        case .wideWorld: "Your panoramas, panning"
        case .goldenHour: "Photos from the day's best light"
        case .whereItBegan: "Your very first photo"
        default: ""
        }
    }

    /// What a tap does; nil while the spell has no action.
    private var action: (() -> Void)? {
        switch spell {
        case .passport: { router.go(.places) }
        case .impossibleDay: { router.push(.impossibleDay(nil)) }
        default: nil
        }
    }

    @ViewBuilder var body: some View {
        if let action {
            Button {
                Haptics.tap()
                action()
            } label: { tile }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(size.labelPrefix)\(spell.title)")
                .accessibilityHint(subtitle)
                .accessibilityAddTraits(.isButton)
        } else {
            tile
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(size.labelPrefix)\(spell.title), coming soon")
        }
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
                LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.65, y: 0.5))
            } else {
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: UnitPoint(x: 0.5, y: 0.5), endPoint: .bottom)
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

/// A rolling skyline: two sine waves whose phase `offset` slides it sideways.
private nonisolated struct RidgeShape: Shape {
    /// Height of the middle line as a fraction of the tile (0 top, 1 bottom).
    var base: CGFloat
    var amplitude: CGFloat
    /// Length of one repeat in points.
    var length: CGFloat
    var offset: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        var x: CGFloat = 0
        while x <= rect.width + 3 {
            let u = (x + offset) / length * 2 * .pi
            let y = rect.height * base + amplitude * sin(u) + amplitude * 0.5 * sin(2 * u + 1.3)
            p.addLine(to: CGPoint(x: rect.minX + x, y: y))
            x += 3
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// The stand-in picture for one spell at one tile size: a full-bleed background and, for most
/// spells, an object about 110 pt square scaled and placed by size (trailing on large and wide,
/// above the title on small).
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
                background(g.size)
                if spell == .goldenHour {
                    goldenSun.position(x: focus(g.size).x, y: g.size.height * sunHeight)
                    ridge(base: sunHeight + 0.16, amplitude: 6, length: 150, speed: 0, color: 0x1C1226)
                } else if spell != .wideWorld {
                    object.frame(width: Self.box, height: Self.box).scaleEffect(scale).position(focus(g.size))
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func background(_ s: CGSize) -> some View {
        switch spell {
        case .silver:
            LinearGradient(colors: [Color(hex: 0x2A2D33), Color(hex: 0x121417)], startPoint: .top, endPoint: .bottom)
        case .passport:
            LinearGradient(colors: [Color(hex: 0x0F4C4F), Color(hex: 0x062A2D)], startPoint: .top, endPoint: .bottom)
        case .impossibleDay:
            LinearGradient(colors: [Color(hex: 0x151B33), Color(hex: 0x0A0D1A)], startPoint: .top, endPoint: .bottom)
        case .whereItBegan:
            LinearGradient(colors: [Color(hex: 0x3A2C20), Color(hex: 0x1A120C)], startPoint: .top, endPoint: .bottom)
        case .goldenHour:
            LinearGradient(colors: [Color(hex: 0x2B1B3D), Color(hex: 0xD9663A), Color(hex: 0xF7B955)], startPoint: .top, endPoint: .bottom)
        case .wideWorld:
            ZStack {
                LinearGradient(colors: [Color(hex: 0x1E3A5F), Color(hex: 0xE8A87C)], startPoint: .top, endPoint: .bottom)
                ridge(base: 0.6, amplitude: 14, length: 260, speed: 14, color: 0x20324A)
                ridge(base: 0.78, amplitude: 10, length: 180, speed: 22, color: 0x0F1A2A)
            }
        default:
            Color.clear
        }
    }

    /// A skyline that pans sideways at `speed` points a second (still under Reduce Motion or at 0).
    /// The shape is drawn once, one repeat wider than the tile, and slid by one repeat in a loop,
    /// so it pans without being redrawn.
    private func ridge(base: CGFloat, amplitude: CGFloat, length: CGFloat, speed: Double, color: UInt32) -> some View {
        GeometryReader { g in
            StandInLoop(still: reduceMotion || speed == 0,
                        animation: .linear(duration: Double(length) / max(speed, 1)).repeatForever(autoreverses: false)) { on in
                RidgeShape(base: base, amplitude: amplitude, length: length, offset: 0)
                    .fill(Color(hex: color))
                    .frame(width: g.size.width + length, height: g.size.height)
                    .offset(x: on ? -length : 0)
            }
        }
        .clipped()
    }

    @ViewBuilder private var object: some View {
        switch spell {
        case .silver: silverFrame
        case .passport: stamps
        case .impossibleDay: pins
        case .whereItBegan: print
        default: EmptyView()
        }
    }

    // Silver: a silver frame with a light sweep.
    private var silverFrame: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xF2F4F7), Color(hex: 0x9AA1AA), Color(hex: 0xE4E7EB), Color(hex: 0x6D737C)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.5), radius: 8, y: 6)
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x6F7C8C), Color(hex: 0x2E3640)], startPoint: .top, endPoint: .bottom))
                .padding(8)
            StandInLoop(still: reduceMotion, animation: .easeInOut(duration: 2.2).delay(1.4).repeatForever(autoreverses: false)) { on in
                LinearGradient(colors: [.clear, .white.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 36)
                    .rotationEffect(.degrees(20))
                    .offset(x: reduceMotion ? 10 : (on ? 90 : -90))
            }
            .frame(width: 84, height: 104)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .frame(width: 84, height: 104)
    }

    // Passport: two rotated ink stamps.
    private var stamps: some View {
        ZStack {
            stamp("ARRIVED", color: Color(hex: 0xF2E3B3), diameter: 84, degrees: -14).offset(x: -16, y: -14)
            stamp("DEPARTED", color: Color(hex: 0xE8836B), diameter: 78, degrees: 12).offset(x: 22, y: 20)
        }
    }

    private func stamp(_ text: String, color: Color, diameter: CGFloat, degrees: Double) -> some View {
        ZStack {
            Circle().strokeBorder(color, lineWidth: 3)
            Circle().strokeBorder(color, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).padding(7)
            VStack(spacing: 2) {
                Image(systemName: "airplane").font(.system(size: 13, weight: .bold))
                Text(text).font(.system(size: 9, weight: .heavy)).tracking(1.2)
            }
            .foregroundStyle(color)
        }
        .frame(width: diameter, height: diameter)
        .rotationEffect(.degrees(degrees))
        .opacity(0.85)
    }

    // One impossible day: two pins joined by a dashed line, a clock halfway.
    private var pins: some View {
        ZStack {
            Path { p in
                p.move(to: CGPoint(x: 16, y: 88))
                p.addCurve(to: CGPoint(x: 94, y: 22), control1: CGPoint(x: 10, y: 20), control2: CGPoint(x: 100, y: 90))
            }
            .stroke(Tokens.fallbackAccent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [2, 6]))
            pin.position(x: 16, y: 88)
            pin.position(x: 94, y: 22)
            Image(systemName: "clock").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.9))
                .frame(width: 28, height: 28).background(Circle().fill(.white.opacity(0.14)))
                .position(x: 55, y: 55)
        }
    }

    private var pin: some View {
        ZStack {
            // One ring that grows and fades, run by the system (no per-frame redraw).
            StandInLoop(still: reduceMotion, animation: .easeOut(duration: 2).repeatForever(autoreverses: false)) { on in
                Circle().stroke(Tokens.fallbackAccent.opacity(on ? 0 : 0.7), lineWidth: 1.5)
                    .scaleEffect(on ? 1 : 0.4)
            }
            .frame(width: 30, height: 30)
            Circle().fill(Tokens.fallbackAccent).frame(width: 12, height: 12)
                .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
        }
    }

    // Golden hour: a low sun with a soft glow that breathes.
    private var goldenSun: some View {
        StandInLoop(still: reduceMotion, animation: .easeInOut(duration: 3.5).repeatForever(autoreverses: true)) { on in
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(hex: 0xFFD27A).opacity(0.85), .clear], center: .center, startRadius: 0, endRadius: 80))
                    .frame(width: 160, height: 160)
                Circle().fill(LinearGradient(colors: [Color(hex: 0xFFE29A), Color(hex: 0xFFB347)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 44, height: 44)
            }
            .scaleEffect(on ? 1.05 : 0.95)
        }
        .scaleEffect(size == .small ? 0.8 : 1)
    }

    // Where it began: a faded, sepia print of the first photo.
    private var print: some View {
        StandInLoop(still: reduceMotion, animation: .easeInOut(duration: 2.25).repeatForever(autoreverses: true)) { on in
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
                        .fill(LinearGradient(colors: [Color(hex: 0xA88A62), Color(hex: 0x6B5238)], startPoint: .top, endPoint: .bottom))
                        .overlay(RadialGradient(colors: [.clear, .black.opacity(0.45)], center: .center, startRadius: 10, endRadius: 50))
                        .padding(.init(top: 8, leading: 8, bottom: 20, trailing: 8))
                )
                .rotationEffect(.degrees(5))
                .shadow(color: .black.opacity(0.5), radius: 6, y: 4)
        }
    }
}
