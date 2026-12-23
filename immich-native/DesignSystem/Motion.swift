import SwiftUI

/// House motion vocabulary (spec §3). Every helper honors Reduce Motion by
/// falling back to a plain crossfade (or nothing, for idle loops).
enum Motion {
    static let spring = Animation.spring(response: 0.5, dampingFraction: 0.8)
    static let snappy = Animation.spring(response: 0.35, dampingFraction: 0.85)
    static let fade = Animation.easeInOut(duration: 0.25)

    static func stagger(_ index: Int, step: Double = 0.06, max: Double = 0.9) -> Double {
        min(max, Double(index) * step)
    }
}

// MARK: Rise — lift 24 pt + fade in, spring.

private struct Rise: ViewModifier {
    var delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 24)
            .onAppear {
                withAnimation(reduceMotion ? Motion.fade : Motion.spring.delay(delay)) { shown = true }
            }
    }
}

// MARK: Bloom — scale 0.55→1, blur 12→0, fade, staggered.

private struct Bloom: ViewModifier {
    var delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown || reduceMotion ? 1 : 0.55)
            .blur(radius: shown || reduceMotion ? 0 : 12)
            .onAppear {
                withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.55, dampingFraction: 0.78).delay(delay)) { shown = true }
            }
    }
}

// MARK: Bob — idle drift 6–12 pt on 3–5 s loops, out of phase.

private struct Bob: ViewModifier {
    var amplitude: CGFloat
    var period: Double
    var phase: Double
    var rotation: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                let s = sin((t / period + phase) * 2 * .pi)
                content
                    .offset(y: CGFloat(s) * amplitude)
                    .rotationEffect(.degrees(rotation * s))
            }
        }
    }
}

// MARK: Sheen — a light sweep across hero cards every 6 s.

private struct Sheen: ViewModifier {
    var period: Double
    var cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
                    let progress = min(1, t / 1.1)   // sweep lasts 1.1 s, then rests
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, .white.opacity(0.28), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.45)
                            .rotationEffect(.degrees(20))
                            .offset(x: -g.size.width * 0.6 + (g.size.width * 1.8) * progress)
                            .opacity(progress < 1 ? 1 : 0)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .blendMode(.plusLighter)
                    .allowsHitTesting(false)
                }
            }
        }
    }
}

// MARK: Pulse / ripple — for pins and live elements.

struct Ripple: View {
    var color: Color = Tokens.fallbackAccent
    var rings = 2
    var period: Double = 2.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Circle().stroke(color.opacity(0.5), lineWidth: 1.5)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(0..<rings, id: \.self) { i in
                        let p = ((t / period) + Double(i) / Double(rings)).truncatingRemainder(dividingBy: 1)
                        Circle()
                            .stroke(color.opacity(0.7 * (1 - p)), lineWidth: 1.5)
                            .scaleEffect(0.4 + p * 1.6)
                    }
                }
            }
        }
    }
}

extension View {
    func rise(delay: Double = 0) -> some View { modifier(Rise(delay: delay)) }
    func bloom(delay: Double = 0) -> some View { modifier(Bloom(delay: delay)) }
    func bloom(index: Int, step: Double = 0.06) -> some View { modifier(Bloom(delay: Motion.stagger(index, step: step))) }
    func bob(amplitude: CGFloat = 8, period: Double = 4, phase: Double = 0, rotation: Double = 0) -> some View {
        modifier(Bob(amplitude: amplitude, period: period, phase: phase, rotation: rotation))
    }
    func sheen(period: Double = 6, cornerRadius: CGFloat = Tokens.radiusCard) -> some View {
        modifier(Sheen(period: period, cornerRadius: cornerRadius))
    }
    func pulse(color: Color = Tokens.fallbackAccent) -> some View {
        background(Ripple(color: color).frame(width: 64, height: 64).allowsHitTesting(false))
    }
}

/// Haptics helper (light impact and selection ticks).
@MainActor enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notify = UINotificationFeedbackGenerator()

    static func tick() { selection.selectionChanged() }
    static func tap() { light.impactOccurred() }
    static func firmTap() { medium.impactOccurred() }
    static func success() { notify.notificationOccurred(.success) }
    static func warning() { notify.notificationOccurred(.warning) }
}
