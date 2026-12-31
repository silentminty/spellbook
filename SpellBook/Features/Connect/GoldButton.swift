import SwiftUI

/// The golden capsule of sign-in and Settings.
struct GoldButton: View {
    let words: String
    let action: () -> Void

    init(_ words: String, action: @escaping () -> Void) {
        self.words = words
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(words).font(.headline)
                .foregroundStyle(Color(hex: 0x14100A))
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(
                    LinearGradient(
                        colors: [Color(hex: 0xFFE2A0), Color(hex: 0xE0A03C)],
                        startPoint: .top, endPoint: .bottom), in: Capsule()
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
