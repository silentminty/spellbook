import SwiftUI

/// By heart as a heart locket holding the current favorite. Awake, it beats. Drawn on a 120 × 150 sheet.
///
/// The favorite is the one By heart has. Like the Bento tile, which isn't built while the table is, the locket
/// brings a new one once per app opening, and one when there is none.
struct TableLocket: View {
    let size: CGSize
    let wake: TableWake
    /// Home is on top, the app is active and nothing covers it.
    let onTop: Bool

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stationaryTable) private var stationary
    @State private var inViewport = false
    private var visible: Bool { stationary || inViewport }
    @State private var face: (key: String, box: CGRect?)?

    private var store: ByHeartStore { session.byHeart }

    private var shouldArrive: Bool {
        visible && onTop && !router.showsByHeart && store.next != nil
            && (store.tileOpening != nil || store.current == nil)
    }

    /// Changes when the photo does, or when a better picture of it arrives.
    private var faceKey: String {
        "\(store.current?.photo.id ?? "")-\(store.current?.image.map { "\(ObjectIdentifier($0).hashValue)" } ?? "")"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TableSpotShadow(opacity: wake.isOpen ? 0.6 : 0.5).onSheet(4, 76, 112, 84)
            chain
            heart
        }
        .tableSheet(120, 150, in: size)
        .task(id: faceKey) {
            guard let image = store.current?.image else {
                face = nil
                return
            }
            let key = faceKey
            let box = await FaceAligner.largestFace(in: image)
            if !Task.isCancelled { face = (key, box) }
        }
        .onScrollVisibilityChange(threshold: 0.4) { inViewport = $0 }
        .onChange(of: shouldArrive, initial: true) {
            guard shouldArrive else { return }
            withAnimation(Motion.fade) {
                if store.arrive() != nil { store.tileOpening = nil }
            }
        }
    }

    private var chain: some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: 60, y: 46))
                path.addCurve(
                    to: CGPoint(x: 92, y: 8), control1: CGPoint(x: 54, y: 20), control2: CGPoint(x: 80, y: 26))
            }
            .stroke(Color(hex: 0xD8AE5C), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [1, 5.5]))
            Circle().stroke(Color(hex: 0xE9C77A), lineWidth: 3.5).onSheet(54, 44, 12, 12)
        }
    }

    @ViewBuilder private var heart: some View {
        if wake.moves {
            locket
                .keyframeAnimator(initialValue: 1.0, repeating: true) { content, scale in
                    content.scaleEffect(scale, anchor: UnitPoint(x: 0.5, y: 95.0 / 150))
                } keyframes: { _ in
                    // One beat and a smaller echo, then a rest.
                    CubicKeyframe(1.07, duration: 0.24)
                    CubicKeyframe(1.02, duration: 0.21)
                    CubicKeyframe(1, duration: 0.19)
                    LinearKeyframe(1, duration: 0.96)
                }
                .transition(.identity)
        } else {
            locket.transition(.identity)
        }
    }

    private var locket: some View {
        ZStack(alignment: .topLeading) {
            picture.onSheet(14, 47, 92, 91)
                // The photo is clipped to the heart, then the gold rim goes over its edge.
                .frame(width: 120, height: 150, alignment: .topLeading)
                .clipShape(LocketHeart())
            LocketHeart().stroke(Color(hex: 0xB98A3C), lineWidth: 9)
            LocketHeart().stroke(Color(hex: 0xF0D28C), lineWidth: 4)
        }
        .frame(width: 120, height: 150, alignment: .topLeading)
    }

    @ViewBuilder private var picture: some View {
        if let landing = store.current {
            ByHeartPhoto(
                image: landing.image, placeholder: ByHeartLooks.look(for: landing.photo).placeholder,
                face: face?.key == faceKey ? face?.box : nil, size: CGSize(width: 92, height: 91),
                isVideo: false, anchor: CGPoint(x: 0.5, y: 0.45)
            )
            .id(landing.photo.id)
            .transition(reduceMotion ? .identity : .opacity)
        } else {
            Color(hex: 0x5A2A3C)
        }
    }
}

/// The locket's outline, in the sheet's own points.
private nonisolated struct LocketHeart: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: 60, y: 138))
            path.addCurve(to: CGPoint(x: 14, y: 72), control1: CGPoint(x: 60, y: 138), control2: CGPoint(x: 14, y: 106))
            path.addArc(
                center: CGPoint(x: 38.96, y: 73.5), radius: 25,
                startAngle: .degrees(-176.56), endAngle: .degrees(-32.68), clockwise: false)
            path.addArc(
                center: CGPoint(x: 81.04, y: 73.5), radius: 25,
                startAngle: .degrees(-147.32), endAngle: .degrees(-3.44), clockwise: false)
            path.addCurve(
                to: CGPoint(x: 60, y: 138), control1: CGPoint(x: 106, y: 106), control2: CGPoint(x: 60, y: 138))
            path.closeSubpath()
        }
    }
}
