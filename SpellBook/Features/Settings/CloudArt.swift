import SwiftUI

/// A cloud with dotted threads to a phone and a tablet. Off, the threads fade and the cloud empties.
struct CloudArt: View {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var onScreen = false

    private static let gold = Color(hex: 0xFFE2A0)
    private static let dark = Color(hex: 0x150D33)

    var body: some View {
        ZStack {
            RestingTimeline(
                minimumInterval: 1.0 / 30, paused: !isOn || reduceMotion || !onScreen || scenePhase != .active
            ) { time in
                // Four dashes in 2.4 s.
                let phase = -(time / 2.4).truncatingRemainder(dividingBy: 1) * 44
                Drawn(path: Self.threads)
                    .stroke(
                        Color(hex: 0xFFD48A),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 9], dashPhase: phase)
                    )
                    .opacity(isOn ? 1 : 0.15)
            }
            Drawn(path: Self.cloud).fill(isOn ? Color(hex: 0xFFD48A).opacity(0.25) : Self.dark)
            Drawn(path: Self.cloud).stroke(Self.gold, lineWidth: 2)
            Drawn(path: Self.devices).fill(Self.dark)
            Drawn(path: Self.devices).stroke(Self.gold, lineWidth: 2)
        }
        .animation(.easeInOut(duration: 0.4), value: isOn)
        .aspectRatio(440.0 / 202, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: 190)
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .accessibilityHidden(true)
    }

    /// A path in the drawing's 440 × 202, whose top is at -12, scaled into the view.
    private nonisolated struct Drawn: Shape {
        let path: Path

        func path(in rect: CGRect) -> Path {
            let scale = min(rect.width / 440, rect.height / 202)
            return path.applying(
                CGAffineTransform(
                    a: scale, b: 0, c: 0, d: scale, tx: rect.midX - 220 * scale, ty: rect.midY - 89 * scale))
        }
    }

    private static let threads = Path { path in
        path.move(to: CGPoint(x: 220, y: 66))
        path.addCurve(
            to: CGPoint(x: 96, y: 126), control1: CGPoint(x: 170, y: 80), control2: CGPoint(x: 110, y: 90))
        path.move(to: CGPoint(x: 220, y: 66))
        path.addCurve(
            to: CGPoint(x: 338, y: 112), control1: CGPoint(x: 270, y: 80), control2: CGPoint(x: 320, y: 86))
    }

    /// Three bumps over a flat bottom.
    private static let cloud = Path { path in
        path.move(to: CGPoint(x: 178, y: 72))
        bump(&path, to: CGPoint(x: 182, y: 21), radius: 26)
        bump(&path, to: CGPoint(x: 251, y: 17), radius: 36)
        bump(&path, to: CGPoint(x: 259, y: 72), radius: 28)
        path.closeSubpath()
    }

    private static let devices = Path { path in
        path.addRoundedRect(
            in: CGRect(x: 76, y: 124, width: 34, height: 62), cornerSize: CGSize(width: 7, height: 7))
        path.addRoundedRect(
            in: CGRect(x: 284, y: 110, width: 104, height: 76), cornerSize: CGSize(width: 9, height: 9))
    }

    /// The shorter arc of a circle of this radius, clockwise on screen from where the path is.
    private static func bump(_ path: inout Path, to end: CGPoint, radius: CGFloat) {
        guard let start = path.currentPoint else { return }
        let dx = end.x - start.x
        let dy = end.y - start.y
        let chord = hypot(dx, dy)
        let height = sqrt(max(0, radius * radius - chord * chord / 4))
        let center = CGPoint(
            x: (start.x + end.x) / 2 - height * dy / chord, y: (start.y + end.y) / 2 + height * dx / chord)
        path.addArc(
            center: center, radius: max(radius, chord / 2),
            startAngle: .radians(atan2(start.y - center.y, start.x - center.x)),
            endAngle: .radians(atan2(end.y - center.y, end.x - center.x)), clockwise: false)
    }
}
