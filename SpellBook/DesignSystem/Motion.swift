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
    /// Idle motion stands still here: something covers the page, it scrolls, or its tiles are being arranged.
    /// What a tap or a swipe set off still plays. Set it with `View.motionRests(_:)`.
    @Entry var motionRests = false
}

extension View {
    /// Idle motion in this view stands still while `rests` is true, and also while it does around this view.
    func motionRests(_ rests: Bool) -> some View {
        transformEnvironment(\.motionRests) { $0 = $0 || rests }
    }
}

extension View {
    /// How this page opens over the one before it: the system's push, or a crossfade with Reduce Motion.
    /// iOS 26 has no crossfade for pages, so there the push stays.
    @ViewBuilder func pageTransition(reduceMotion: Bool) -> some View {
        if #available(iOS 27, *) {
            navigationTransition(
                reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        } else {
            self
        }
    }

    /// The same, but the page grows out of the view marked with this id in `namespace`, if there is one.
    @ViewBuilder func pageTransition(
        reduceMotion: Bool, zoomingFrom id: some Hashable, in namespace: Namespace.ID?
    ) -> some View {
        if !reduceMotion, let namespace {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            pageTransition(reduceMotion: reduceMotion)
        }
    }
}

/// Draws something that moves by itself, for the time it is given. At rest (`motionRests`, or `paused`) the time
/// stands still, and afterwards it goes on from there.
struct RestingTimeline<Content: View>: View {
    let minimumInterval: Double
    var paused = false
    @ViewBuilder let content: (TimeInterval) -> Content
    @Environment(\.motionRests) private var motionRests
    @State private var clock = RestingClock()

    var body: some View {
        let rests = motionRests || paused
        TimelineView(.animation(minimumInterval: minimumInterval, paused: rests)) { context in
            content(clock.time(at: context.date))
        }
        .onChange(of: rests, initial: true) { clock.rest(rests, at: .now) }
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
                withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.55, dampingFraction: 0.78).delay(delay))
                { appeared = true }
            }
    }
}

// MARK: Bob — idle drift 6–12 pt on 3–5 s loops, out of phase.

private struct Bob: ViewModifier {
    var amplitude: CGFloat
    var period: Double
    var phase: Double
    var rotation: Double
    var report: ((CGFloat) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            RestingTimeline(minimumInterval: 1.0 / 60) { t in
                let s = sin((t / period + phase) * 2 * .pi)
                let _ = report?(CGFloat(s) * amplitude)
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
                SheenSweeps(rhythm: SheenRhythm(period: period), cornerRadius: cornerRadius)
            }
        }
    }
}

/// The light of `Sheen`. Between two sweeps there is nothing to draw and no timeline runs.
private struct SheenSweeps: View {
    let rhythm: SheenRhythm
    let cornerRadius: CGFloat
    @Environment(\.motionRests) private var rests
    @State private var clock = RestingClock()
    @State private var sweeping = false

    var body: some View {
        ZStack {
            if sweeping {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: rests)) { context in
                    if let progress = rhythm.progress(at: clock.time(at: context.date)) { light(progress) }
                }
                .transition(.identity)
            }
        }
        .allowsHitTesting(false)
        .onChange(of: rests, initial: true) { clock.rest(rests, at: .now) }
        // At rest a sweep under way stays on the card where it is.
        .task(id: rests) {
            guard !rests else { return }
            do {
                while true {
                    try await Task.sleep(for: .seconds(rhythm.untilNext(at: clock.time(at: .now))))
                    sweeping = true
                    try await Task.sleep(for: .seconds(rhythm.untilEnd(at: clock.time(at: .now))))
                    sweeping = false
                }
            } catch { return }
        }
    }

    private func light(_ progress: Double) -> some View {
        GeometryReader { g in
            LinearGradient(colors: [.clear, .white.opacity(0.28), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.45)
                .rotationEffect(.degrees(20))
                .offset(x: -g.size.width * 0.6 + (g.size.width * 1.8) * progress)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .blendMode(.plusLighter)
    }
}

extension View {
    func rise(delay: Double = 0) -> some View { modifier(Rise(delay: delay)) }
    /// With `isOn` false the view is simply there.
    func bloom(delay: Double = 0, isOn: Bool = true) -> some View { modifier(Bloom(delay: delay, isOn: isOn)) }
    func bloom(index: Int, step: Double = 0.06) -> some View {
        modifier(Bloom(delay: Motion.stagger(index, step: step)))
    }
    /// `report` hears how far down it is each time it is drawn.
    func bob(
        amplitude: CGFloat = 8, period: Double = 4, phase: Double = 0, rotation: Double = 0,
        report: ((CGFloat) -> Void)? = nil
    ) -> some View {
        modifier(Bob(amplitude: amplitude, period: period, phase: phase, rotation: rotation, report: report))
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
