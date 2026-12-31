import SwiftUI

/// The quiet words on a page of Settings.
struct SettingsCaption: View {
    let words: String
    init(_ words: String) { self.words = words }

    var body: some View {
        Text(words).font(.footnote).foregroundStyle(Tokens.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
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
