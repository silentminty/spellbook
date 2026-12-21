import SwiftUI

/// The "sky" layout of the Home spells: a deep navy sky that fades in from the page background,
/// faint background stars, dashed constellation lines and one sparkle star per spell, with its
/// name underneath. Today's spell is the biggest star, with a halo and a subtitle.
///
/// Placement comes from `SpellSky.layout`. Everything that moves is a system-run animation (a state
/// flip with `repeatForever`); nothing redraws per frame. The backdrop is drawn once. All motion
/// stops under Reduce Motion.
struct SpellSkyView: View {
    /// The spells to show, in saved order.
    let visible: [SpellID]
    /// Today's spell: the hero star.
    let hero: SpellID?
    /// The hero's short subtitle (the text its bento tile shows).
    let heroSubtitle: String
    /// How far the sky reaches past the view's sides, so it runs to the screen edges instead of
    /// sitting in the page margins like a card.
    var bleed: CGFloat = 20
    /// Long press anywhere on the sky.
    var onArrange: () -> Void = {}

    @Environment(\.castSpell) private var cast
    @State private var width: CGFloat = 0

    var body: some View {
        let layout = SpellSky.layout(visible: visible, hero: hero, width: width)
        let order = Dictionary(uniqueKeysWithValues: visible.enumerated().map { ($1, $0) })
        ZStack(alignment: .topLeading) {
            ForEach(Array(layout.stars.enumerated()), id: \.element.id) { i, star in
                SkyStar(star: star, index: i, subtitle: star.magnitude == .hero ? heroSubtitle : nil) { cast(star.id) }
                    .accessibilitySortPriority(Double(visible.count - (order[star.id] ?? 0)))
            }
            if !layout.stars.isEmpty {
                Text("Tap a star to cast it · hold to arrange")
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .padding(.leading, SpellSky.sideMargin)
                    .offset(y: layout.height - 40)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: layout.height, alignment: .top)
        .background {
            SkyBackdrop(layout: layout, width: width, bleed: bleed).equatable()
                .padding(.horizontal, -bleed)
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.5) { onArrange() }
        .accessibilityElement(children: .contain)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

// MARK: - Backdrop

/// The night sky, its two soft glows, background dots and dashed lines. No panel: every edge
/// fades into the page. Equatable so it is drawn again only when the layout changes, never
/// because a star twinkles.
private struct SkyBackdrop: View, Equatable {
    let layout: SpellSky.Layout
    let width: CGFloat
    let bleed: CGFloat

    static let warm = Color(hex: 0xFF8A4C)
    private static let violet = Color(hex: 0x4A3AFF)

    var body: some View {
        GeometryReader { g in
            let size = g.size
            ZStack(alignment: .topLeading) {
                RadialGradient(colors: [Color(hex: 0x141A3A), Color(hex: 0x0A0C1E), Color(hex: 0x05060F)],
                               center: UnitPoint(x: 0.5, y: 0.3), startRadius: 0, endRadius: max(size.height, size.width) * 0.75)
                // Soft glows are plain radial gradients, not blurs, so they cost nothing to keep on screen.
                // The warm glow sits behind today's spell, as in the mockup.
                glow(Self.warm, opacity: 0.3, radius: 210)
                    .position(x: (layout.stars.first.map { $0.center.x } ?? size.width * 0.3) + bleed - 30,
                              y: (layout.stars.first.map { $0.center.y } ?? 120) + 20)
                glow(Self.violet, opacity: 0.34, radius: 180).position(x: size.width * 0.92, y: size.height * 0.62)
                Canvas { context, canvasSize in
                    drawDots(&context, size: canvasSize)
                    context.translateBy(x: bleed, y: 0)
                    drawLines(&context)
                }
            }
            .frame(width: size.width, height: size.height)
            .mask(edgeFade(size))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func glow(_ color: Color, opacity: Double, radius: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(opacity), color.opacity(opacity * 0.35), .clear],
                                 center: .center, startRadius: 0, endRadius: radius))
            .frame(width: radius * 2, height: radius * 2)
    }

    /// Opaque in the middle, clear at every edge: top and bottom over ~110 pt, the sides over the bleed.
    private func edgeFade(_ size: CGSize) -> some View {
        let v = min(0.3, 110 / max(size.height, 1))
        let h = min(0.2, max(bleed, 12) / max(size.width, 1))
        return LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: v),
                                      .init(color: .black, location: 1 - v), .init(color: .clear, location: 1)],
                              startPoint: .top, endPoint: .bottom)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: h),
                                         .init(color: .black, location: 1 - h), .init(color: .clear, location: 1)],
                                 startPoint: .leading, endPoint: .trailing))
    }

    private func drawDots(_ context: inout GraphicsContext, size: CGSize) {
        // Same dots on every launch; about one per 1,800 square points.
        var rng = SeededGenerator(seed: 0x5EED_5CA7)
        let count = Int(size.width * size.height / 1800)
        for _ in 0..<count {
            let x = CGFloat.random(in: 0...1, using: &rng) * size.width
            let y = CGFloat.random(in: 0...1, using: &rng) * size.height
            let r = CGFloat.random(in: 0.4...1.1, using: &rng)
            let a = Double.random(in: 0.2...0.7, using: &rng)
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(a)))
        }
    }

    private func drawLines(_ context: inout GraphicsContext) {
        let stars = Dictionary(uniqueKeysWithValues: layout.stars.map { ($0.id, $0) })
        let style = StrokeStyle(lineWidth: 1, lineCap: .round, dash: [3, 4])
        for line in layout.lines {
            guard let a = stars[line.from], let b = stars[line.to] else { continue }
            // Stop short of both stars so the dashes don't run through the glyphs.
            let dx = b.center.x - a.center.x, dy = b.center.y - a.center.y
            let length = (dx * dx + dy * dy).squareRoot()
            let ra = SkyStar.clearance(a.magnitude), rb = SkyStar.clearance(b.magnitude)
            guard length > ra + rb + 8 else { continue }
            let ux = dx / length, uy = dy / length
            var p = Path()
            p.move(to: CGPoint(x: a.center.x + ux * ra, y: a.center.y + uy * ra))
            p.addLine(to: CGPoint(x: b.center.x - ux * rb, y: b.center.y - uy * rb))
            context.stroke(p, with: .color(Color(red: 190 / 255, green: 205 / 255, blue: 1).opacity(0.28)), style: style)
        }
    }

    static func == (l: SkyBackdrop, r: SkyBackdrop) -> Bool {
        l.layout == r.layout && l.width == r.width && l.bleed == r.bleed
    }
}

// MARK: - Star

/// A 4-point sparkle: concave sides pulled toward the middle.
private nonisolated struct SparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        // The mockup's star is slim: sides pulled well in.
        let pull = 0.09
        func control(_ dx: Double, _ dy: Double) -> CGPoint {
            CGPoint(x: c.x + dx * rect.width * pull, y: c.y + dy * rect.height * pull)
        }
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: c.y), control: control(1, -1))
        p.addQuadCurve(to: CGPoint(x: c.x, y: rect.maxY), control: control(1, 1))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: c.y), control: control(-1, 1))
        p.addQuadCurve(to: CGPoint(x: c.x, y: rect.minY), control: control(-1, -1))
        p.closeSubpath()
        return p
    }
}

/// Flips `on` once the view appears, so `animation` repeats on the change and the system runs it.
private struct SkyLoop<Content: View>: View {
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

/// One spell's star: sparkle, name and (for the hero) subtitle, in the box the layout gave it.
private struct SkyStar: View {
    let star: SpellSky.Star
    let index: Int
    let subtitle: String?
    let cast: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far from a star's center a constellation line stops.
    static func clearance(_ m: SpellSky.Magnitude) -> CGFloat {
        switch m { case .hero: 34; case .bright: 18; case .dim: 14 }
    }

    /// Sizes and colors from the SE mockup: bright stars 22–26 pt, dim ones 14–18 pt.
    private var glyphSize: CGFloat {
        switch star.magnitude {
        case .hero: 48
        case .bright: [26, 22, 24][index % 3]
        case .dim: [18, 14, 16][index % 3]
        }
    }

    private var tint: Color {
        switch star.magnitude {
        case .hero: Color(hex: 0xFFF4E0)
        case .bright: Color(hex: 0xDFE6F0)
        case .dim: Color(hex: 0xC8D2FF)
        }
    }

    private var casts: Bool { SpellCaster.casts(star.id) }

    private var accessibilityText: String {
        let name = star.id.title
        let base = casts ? name : "\(name), coming soon"
        if star.magnitude == .hero { return "Today's spell, \(base): \(subtitle ?? "")" }
        return base
    }

    var body: some View {
        Group {
            if casts {
                // The whole box (star and label) is the touch target, so the frame sits inside the label.
                Button(action: cast) { boxed }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(.isButton)
            } else {
                boxed
            }
        }
        .offset(x: star.box.minX, y: star.box.minY)
        .rise(delay: 0.1 + Motion.stagger(index, step: 0.06))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var boxed: some View {
        art
            .frame(width: star.box.width, height: star.box.height, alignment: .top)
            .contentShape(Rectangle())
    }

    private var art: some View {
        VStack(spacing: star.magnitude == .hero ? 4 : 2) {
            glyph
                .frame(height: SpellSky.glyphBand(star.magnitude))
            Text(star.id.title)
                .font(.system(size: star.magnitude == .hero ? 15 : 13, weight: labelWeight))
                .foregroundStyle(.white.opacity(labelOpacity))
                .lineLimit(1).minimumScaleFactor(0.75)
            if let subtitle, star.magnitude == .hero {
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .multilineTextAlignment(.center)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var labelWeight: Font.Weight {
        switch star.magnitude {
        case .hero: .heavy
        case .bright: .bold
        case .dim: .semibold
        }
    }

    private var labelOpacity: Double {
        switch star.magnitude {
        case .hero: 1
        case .bright: 0.88
        case .dim: 0.72
        }
    }

    private var glyph: some View {
        ZStack {
            if star.magnitude == .hero {
                // A plain radial gradient, not a blur, so it costs nothing to keep on screen.
                SkyLoop(still: reduceMotion, animation: .easeInOut(duration: 3).repeatForever(autoreverses: true)) { on in
                    Circle()
                        .fill(RadialGradient(colors: [SkyBackdrop.warm.opacity(0.9), SkyBackdrop.warm.opacity(0.3), .clear],
                                             center: .center, startRadius: 0, endRadius: 42))
                        .frame(width: 84, height: 84)
                        .scaleEffect(on ? 1.1 : 0.9)
                        .opacity(on ? 0.8 : 0.45)
                }
            }
            // Each star twinkles at its own pace so they never pulse together.
            SkyLoop(still: reduceMotion, animation: .easeInOut(duration: 1.8 + Double(index % 5) * 0.35)
                .delay(Double(index % 7) * 0.3).repeatForever(autoreverses: true)) { on in
                SparkleShape()
                    .fill(tint)
                    .frame(width: glyphSize, height: glyphSize)
                    .scaleEffect(on ? 1.08 : 0.85)
                    .opacity(on ? 1 : 0.8)
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview("Spell sky") {
    ScrollView {
        SpellSkyView(visible: SpellID.defaultOrder, hero: .yearsAgoToday, heroSubtitle: "10 years · 99 photos")
            .padding(.horizontal, 20)
            .environment(\.castSpell, SpellCast())
    }
    .background(Tokens.ground)
    .preferredColorScheme(.dark)
}
