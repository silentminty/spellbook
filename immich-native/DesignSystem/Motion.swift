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

extension EnvironmentValues {
    /// Idle motion holds still here, as on Home's tiles while they are being arranged.
    @Entry var motionRests = false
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
    var isOn = true
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: Bool { appeared || !isOn }

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown || reduceMotion ? 1 : 0.55)
            .blur(radius: shown || reduceMotion ? 0 : 12)
            .onAppear {
                withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.55, dampingFraction: 0.78).delay(delay)) { appeared = true }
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
    @Environment(\.motionRests) private var rests

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: rests)) { ctx in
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

extension View {
    func rise(delay: Double = 0) -> some View { modifier(Rise(delay: delay)) }
    /// With `isOn` false the view is simply there.
    func bloom(delay: Double = 0, isOn: Bool = true) -> some View { modifier(Bloom(delay: delay, isOn: isOn)) }
    func bloom(index: Int, step: Double = 0.06) -> some View { modifier(Bloom(delay: Motion.stagger(index, step: step))) }
    func bob(amplitude: CGFloat = 8, period: Double = 4, phase: Double = 0, rotation: Double = 0) -> some View {
        modifier(Bob(amplitude: amplitude, period: period, phase: phase, rotation: rotation))
    }
    func sheen(period: Double = 6, cornerRadius: CGFloat = Tokens.radiusCard) -> some View {
        modifier(Sheen(period: period, cornerRadius: cornerRadius))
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
