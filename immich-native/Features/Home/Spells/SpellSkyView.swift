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
    /// The Home glow color, used for the hero's halo.
    var glow: Color = Tokens.fallbackAccent
    /// Long press anywhere on the sky.
    var onArrange: () -> Void = {}

    @Environment(\.castSpell) private var cast
    @State private var width: CGFloat = 0

    var body: some View {
        let layout = SpellSky.layout(visible: visible, hero: hero, width: width)
        let order = Dictionary(uniqueKeysWithValues: visible.enumerated().map { ($1, $0) })
        ZStack(alignment: .topLeading) {
            SkyBackdrop(layout: layout, width: width).equatable()
            ForEach(Array(layout.stars.enumerated()), id: \.element.id) { i, star in
                SkyStar(star: star, index: i, subtitle: star.magnitude == .hero ? heroSubtitle : nil, glow: glow) { cast(star.id) }
                    .accessibilitySortPriority(Double(visible.count - (order[star.id] ?? 0)))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: layout.height, alignment: .top)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.5) { onArrange() }
        .accessibilityElement(children: .contain)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

// MARK: - Backdrop

/// The sky panel, background dots and dashed lines. Equatable so it is drawn again only when
/// the layout changes, never because a star twinkles.
private struct SkyBackdrop: View, Equatable {
    let layout: SpellSky.Layout
    let width: CGFloat

    private static let top = Color(hex: 0x0B1434)
    private static let bottom = Color(hex: 0x050816)

    var body: some View {
        ZStack {
            LinearGradient(colors: [Self.top, Self.bottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(hex: 0x24336E).opacity(0.45), .clear],
                           center: UnitPoint(x: 0.3, y: 0.2), startRadius: 0, endRadius: max(width, 200))
            Canvas { context, size in
                drawDots(&context, size: size)
                drawLines(&context)
            }
        }
        // Fades in from the page background at the top edge.
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: min(0.5, 90 / max(layout.height, 1)))],
                             startPoint: .top, endPoint: .bottom))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func drawDots(_ context: inout GraphicsContext, size: CGSize) {
        // Same dots on every launch; about one per 2,200 square points.
        var rng = SeededGenerator(seed: 0x5EED_5CA7)
        let count = Int(size.width * size.height / 2200)
        for _ in 0..<count {
            let x = CGFloat.random(in: 0...1, using: &rng) * size.width
            let y = CGFloat.random(in: 0...1, using: &rng) * size.height
            let r = CGFloat.random(in: 0.5...1.3, using: &rng)
            let a = Double.random(in: 0.18...0.5, using: &rng)
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(a)))
        }
    }

    private func drawLines(_ context: inout GraphicsContext) {
        let centers = Dictionary(uniqueKeysWithValues: layout.stars.map { ($0.id, $0.center) })
        let style = StrokeStyle(lineWidth: 1, lineCap: .round, dash: [3, 5])
        for line in layout.lines {
            guard let a = centers[line.from], let b = centers[line.to] else { continue }
            // Stop short of both stars so the dashes don't run through the glyphs.
            let dx = b.x - a.x, dy = b.y - a.y
            let length = (dx * dx + dy * dy).squareRoot()
            guard length > 36 else { continue }
            let ux = dx / length, uy = dy / length
            var p = Path()
            p.move(to: CGPoint(x: a.x + ux * 18, y: a.y + uy * 18))
            p.addLine(to: CGPoint(x: b.x - ux * 18, y: b.y - uy * 18))
            context.stroke(p, with: .color(Color(red: 190 / 255, green: 205 / 255, blue: 1).opacity(0.28)), style: style)
        }
    }
}

// MARK: - Star

/// A 4-point sparkle: concave sides pulled toward the middle.
private nonisolated struct SparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let pull = 0.16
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
    let glow: Color
    let cast: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var glyphSize: CGFloat {
        switch star.magnitude {
        case .hero: 48
        case .bright: 24
        case .dim: 16
        }
    }

    private var tint: Color {
        switch star.magnitude {
        case .hero: .white
        case .bright: Color(hex: 0xE6ECFF)
        case .dim: Color(hex: 0xA9B8E8)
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
        VStack(spacing: 4) {
            glyph
                .frame(height: SpellSky.glyphBand(star.magnitude))
            Text(star.id.title)
                .font((star.magnitude == .hero ? Font.subheadline : .caption).weight(star.magnitude == .dim ? .medium : .semibold))
                .foregroundStyle(star.magnitude == .dim ? Tokens.textSecondary : .white)
                .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
            if let subtitle, star.magnitude == .hero {
                Text(subtitle).font(.caption2).foregroundStyle(Tokens.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var glyph: some View {
        ZStack {
            if star.magnitude == .hero {
                // A plain radial gradient, not a blur, so it costs nothing to keep on screen.
                SkyLoop(still: reduceMotion, animation: .easeInOut(duration: 3.4).repeatForever(autoreverses: true)) { on in
                    Circle()
                        .fill(RadialGradient(colors: [glow.opacity(0.55), glow.opacity(0.18), .clear],
                                             center: .center, startRadius: 0, endRadius: 46))
                        .frame(width: 92, height: 92)
                        .scaleEffect(on ? 1.12 : 0.9)
                        .opacity(on ? 1 : 0.75)
                }
            }
            // Each star twinkles at its own pace so they never pulse together.
            SkyLoop(still: reduceMotion, animation: .easeInOut(duration: 1.8 + Double(index % 5) * 0.35)
                .delay(Double(index % 7) * 0.3).repeatForever(autoreverses: true)) { on in
                SparkleShape()
                    .fill(tint)
                    .frame(width: glyphSize, height: glyphSize)
                    .scaleEffect(on ? 1 : 0.86)
                    .opacity(on ? 1 : (star.magnitude == .dim ? 0.5 : 0.7))
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview("Spell sky") {
    ScrollView {
        SpellSkyView(visible: SpellID.defaultOrder, hero: .spin, heroSubtitle: "Land on a random day")
            .environment(\.castSpell, SpellCast())
    }
    .background(Tokens.ground)
    .preferredColorScheme(.dark)
}
