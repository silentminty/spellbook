import SwiftUI

/// One key for each permission on a golden ring, and a box that says what the picked one is for.
struct KeyRingView: View {
    let statuses: [String: KeyPermission.Status]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: String?
    @State private var revealed = 0

    var body: some View {
        let shown = KeyRing.shown(picked: picked, statuses: statuses)
        VStack(alignment: .leading, spacing: 18) {
            ring(shown)
                .frame(width: KeyRing.size.width, height: KeyRing.size.height)
                .frame(maxWidth: .infinity)
            box(shown)
        }
        // Marks come in one after another, as on sign-in.
        .task(id: statuses) {
            revealed = 0
            guard !statuses.isEmpty, !reduceMotion else { return }
            for index in KeyRing.keys.indices {
                if index > 0 {
                    do { try await Task.sleep(for: .milliseconds(65)) } catch { return }
                }
                revealed = index + 1
            }
        }
    }

    private func ring(_ shown: KeyRing.Key?) -> some View {
        ZStack {
            Circle().strokeBorder(Color(hex: 0xE0A03C), lineWidth: 7)
                .frame(width: 76, height: 76)
                .shadow(color: Color(hex: 0xFFBE5A).opacity(0.35), radius: 20)
                .position(KeyRing.center)
                .accessibilityHidden(true)

            ForEach(KeyRing.keys.enumerated(), id: \.element.id) { index, key in
                drawing(key, status: reduceMotion || index < revealed ? statuses[key.id] : nil)
                    .shadow(color: Color(hex: 0xFFD68C).opacity(shown?.id == key.id ? 0.95 : 0), radius: 10)
                    .brightness(shown?.id == key.id ? 0.15 : 0)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }

            ForEach(KeyRing.keys) { key in
                Button {
                    picked = key.id
                } label: {
                    Color.clear
                        .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .contentShape(.hoverEffect, Circle())
                .hoverEffect(.highlight)
                .accessibilityLabel(label(key))
                .accessibilityAddTraits(shown?.id == key.id ? .isSelected : [])
                .position(KeyRing.target(of: key))
            }
        }
    }

    /// Dim until its mark is in, a dotted red outline when it is missing.
    private func drawing(_ key: KeyRing.Key, status: KeyPermission.Status?) -> some View {
        let missing = status == .missing
        let color = Color(hex: missing ? 0xFF9A8A : key.permission.required ? 0xFFD48A : 0xC9A060)
        let length: CGFloat = key.permission.required ? 1 : 104.0 / 120
        return KeyShape()
            .stroke(
                color, style: StrokeStyle(lineWidth: 5.5, lineCap: .round, dash: missing ? [3, 9] : [])
            )
            .frame(width: 44, height: 120)
            .scaleEffect(length, anchor: .top)
            .opacity(status == .granted || missing ? 1 : 0.35)
            // Around the middle of the ring, which is 24 above the key.
            .rotationEffect(.degrees(key.angle), anchor: UnitPoint(x: 0.5, y: -24.0 / 120))
            .position(x: KeyRing.center.x, y: KeyRing.center.y + 24 + 60)
            .animation(.easeOut(duration: 0.15), value: status)
    }

    private func label(_ key: KeyRing.Key) -> String {
        let group = key.permission.required ? "required" : "optional"
        return "\(key.id), \(group), \(statuses[key.id].permissionWord)"
    }

    private func box(_ shown: KeyRing.Key?) -> some View {
        let words = KeyRing.words(for: shown, statuses: statuses)
        let missing = shown.map { statuses[$0.id] == .missing } ?? false
        let shape = RoundedRectangle(cornerRadius: 18)
        return VStack(alignment: .leading, spacing: 2) {
            Text(words.name).font(.subheadline.monospaced().weight(.semibold))
                .foregroundStyle(Color(hex: missing ? 0xFFB4A8 : 0xFFE2A0))
            Text(words.use).font(.subheadline).foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
        .background(Color(hex: 0xFFD48A).opacity(0.08), in: shape)
        .overlay(
            shape.strokeBorder(
                missing ? Color(hex: 0xFF9A8A) : Color(hex: 0xFFD48A).opacity(0.45), lineWidth: 1.5)
        )
        .accessibilityElement(children: .combine)
    }
}

/// A key hanging down from its bow, drawn 44 × 120.
private nonisolated struct KeyShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addEllipse(in: CGRect(x: 10, y: 6, width: 24, height: 24))
        path.move(to: CGPoint(x: 22, y: 31))
        path.addLine(to: CGPoint(x: 22, y: 104))
        path.move(to: CGPoint(x: 22, y: 84))
        path.addLine(to: CGPoint(x: 34, y: 84))
        path.move(to: CGPoint(x: 22, y: 100))
        path.addLine(to: CGPoint(x: 37, y: 100))
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
