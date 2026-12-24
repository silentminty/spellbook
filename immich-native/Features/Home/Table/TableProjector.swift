import SwiftUI

/// Spin as a slide projector with its round tray, one slide in the photo's color. Awake, the lamp comes on and
/// the tray turns. Drawn on a 230 × 170 sheet.
///
/// Like the Bento tile, which isn't built while the table is, the projector moves on to a new day once after
/// the app is opened again, when it first comes into view.
struct TableProjector: View {
    /// The photo Spin is on has this color. Nil before the first photo.
    let color: Color?
    let size: CGSize
    let wake: TableWake
    /// Home is on top, the app is active and nothing covers it.
    let onTop: Bool
    /// True while the new day is being picked: the page opened then does the spin itself.
    @Binding var picking: Bool

    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    private var store: SpinStore { session.spin }
    private var shouldMoveOn: Bool { visible && onTop && store.tileOpening != nil && store.current != nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TableSpotShadow(opacity: wake.isOpen ? 0.6 : 0.5).onSheet(46, 132, 190, 50)
            beam
            lens
            housing
            TableTurning(moves: wake.moves) { seconds in
                tray.rotationEffect(.degrees(TableArt.trayAngle(seconds: seconds)))
            }
            .onSheet(79, 22, 124, 124)
            Circle().fill(Color(hex: 0xE8683C)).onSheet(73, 133, 10, 10)
        }
        .tableSheet(230, 170, in: size)
        .onScrollVisibilityChange(threshold: 0.4) { visible = $0 }
        .onChange(of: shouldMoveOn, initial: true) {
            guard shouldMoveOn, let opening = store.tileOpening else { return }
            store.tileOpening = nil
            // At launch the first day is already on the projector.
            guard opening == .newDay else { return }
            picking = true
            Task {
                await store.spin()
                picking = false
            }
        }
    }

    /// The lamp's light, a drawn cone from the lens to past the table's left.
    private var beam: some View {
        Path { path in
            path.move(to: CGPoint(x: 40, y: 78))
            path.addLine(to: CGPoint(x: -120, y: 0))
            path.addLine(to: CGPoint(x: -120, y: 190))
            path.addLine(to: CGPoint(x: 40, y: 104))
            path.closeSubpath()
        }
        // The path's box runs from -120 to 40 of this 230 point wide frame.
        .fill(LinearGradient(colors: [Color(hex: 0xFFE9BE, opacity: 0.75), Color(hex: 0xFFE9BE, opacity: 0)],
                             startPoint: UnitPoint(x: 40.0 / 230, y: 0.5), endPoint: UnitPoint(x: -120.0 / 230, y: 0.5)))
        .frame(width: 230, height: 170)
        .opacity(wake.isOpen ? 1 : 0)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: wake.isOpen)
        .allowsHitTesting(false)
    }

    private var lens: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x5A5E6C)).onSheet(34, 70, 30, 42)
            RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x8D92A3)).onSheet(28, 66, 14, 50)
        }
    }

    private var housing: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 24).fill(Color(hex: 0x6F7484)).onSheet(58, 18, 166, 142)
            RoundedRectangle(cornerRadius: 24).fill(Color(hex: 0xC6C9D2)).onSheet(58, 14, 166, 140)
        }
    }

    /// The tray seen from above, drawn around its own center.
    private var tray: some View {
        ZStack {
            Circle().fill(Color(hex: 0x23252E))
            // The slides in their slots, and the one in the photo's color.
            Circle().stroke(Color(hex: 0xF2EADB), style: StrokeStyle(lineWidth: 16, dash: [3.2, 4.81]))
                .frame(width: 102, height: 102)
            Circle().trim(from: 0, to: 3.2 / (.pi * 102)).stroke(color ?? Color(hex: 0xE8883C), lineWidth: 16)
                .frame(width: 102, height: 102)
                .rotationEffect(.degrees(-90))
            Circle().fill(Color(hex: 0x353846)).frame(width: 68, height: 68)
            Capsule().fill(Color(hex: 0x8D92A3)).frame(width: 4, height: 32).offset(y: -14)
            Circle().fill(Color(hex: 0x8D92A3)).frame(width: 18, height: 18)
        }
        .frame(width: 124, height: 124)
    }
}
