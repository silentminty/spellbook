import SwiftUI

/// The golden capsule of sign-in and Settings; `outlined` is the quieter one beside it.
struct GoldButton: View {
    let words: String
    var outlined = false
    let action: () -> Void

    init(_ words: String, outlined: Bool = false, action: @escaping () -> Void) {
        self.words = words
        self.outlined = outlined
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(words).font(.headline)
                .foregroundStyle(outlined ? Color(hex: 0xFFE2A0) : Color(hex: 0x14100A))
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background {
                    if outlined {
                        Capsule().strokeBorder(Color(hex: 0xE8B65C), lineWidth: 1.5)
                    } else {
                        Capsule().fill(
                            LinearGradient(
                                colors: [Color(hex: 0xFFE2A0), Color(hex: 0xE0A03C)],
                                startPoint: .top, endPoint: .bottom))
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
