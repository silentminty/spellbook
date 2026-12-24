import SwiftUI

/// A spell that doesn't have its object yet: a glass disc with the spell's emblem. It is drawn, not blurred.
struct TableStandIn: View {
    static let side: CGFloat = 72

    let spell: SpellID
    let awake: Bool

    var body: some View {
        Image(systemName: SpellLore.emblem(spell))
            .font(.system(size: 28, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: Self.side, height: Self.side)
            .background {
                Circle().fill(Color(hex: 0x2A3047))
                Circle().fill(LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom))
                Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
            }
            .background {
                Circle()
                    .fill(RadialGradient(colors: [.black.opacity(awake ? 0.6 : 0.5), .clear], center: .center,
                                         startRadius: Self.side * 0.3, endRadius: Self.side * 0.72))
                    .frame(width: Self.side * 1.44, height: Self.side * 1.44)
                    .offset(y: awake ? 12 : 7)
            }
            .contentShape(Circle())
    }
}
