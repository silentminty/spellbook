import SwiftUI

/// The quiet words on a page of Settings.
struct SettingsCaption: View {
    let words: String
    init(_ words: String) { self.words = words }

    var body: some View {
        Text(words).font(.body).foregroundStyle(Tokens.textSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A switch on a page of Settings.
struct SettingsSwitch: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(title, isOn: $isOn)
            .font(.body.weight(.medium))
            .tint(Color(hex: 0xE0A03C))
            .frame(minHeight: Tokens.tapTarget)
    }
}

/// The quiet glass button on a page of Settings.
struct SettingsButton: View {
    let words: String
    let action: () -> Void

    init(_ words: String, action: @escaping () -> Void) {
        self.words = words
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(words).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 18)
                .frame(minHeight: Tokens.tapTarget)
                .glassCapsule(fill: 0.08)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
    }
}
