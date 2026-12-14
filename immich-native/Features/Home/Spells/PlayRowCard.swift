import SwiftUI

/// Play your library: a slim row, "Every video is a key", with a row of glowing keys. Opens Play.
struct PlayRowCard: View {
    @Environment(Router.self) private var router

    var body: some View {
        Button {
            Haptics.tap()
            router.push(.play)
        } label: {
            SpellCardShell(height: 72) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Play your library").font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                        Text("Every video is a key").font(.caption).foregroundStyle(Tokens.textSecondary)
                    }
                    Spacer(minLength: 0)
                    PlayKeys(columns: 6, key: CGSize(width: 18, height: 26), spacing: 5)
                }
                .padding(.horizontal, 18)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Play your library")
        .accessibilityHint("Every video is a key")
        .accessibilityAddTraits(.isButton)
    }
}
