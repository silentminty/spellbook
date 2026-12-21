import SwiftUI

/// Play your library: a slim row, "Every video is a key", with a row of glowing keys. Opens Play.
struct PlayRowCard: View {
    let size: SpellTileSize
    @Environment(Router.self) private var router

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Play your library").font(size == .large ? .title3.weight(.heavy) : .subheadline.weight(.heavy))
                .foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.85)
            Text("Every video is a key").font(.caption).foregroundStyle(Tokens.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    var body: some View {
        Button {
            Haptics.tap()
            router.push(.play)
        } label: {
            SpellCardShell(size: size) {
                switch size {
                case .large:
                    VStack(alignment: .leading, spacing: 12) {
                        titleBlock.padding(.top, size.chipClearance)
                        Spacer(minLength: 0)
                        PlayKeys(columns: 6, key: CGSize(width: 42, height: 52), spacing: 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 16)
                case .wide:
                    HStack(spacing: 14) {
                        titleBlock
                        Spacer(minLength: 0)
                        PlayKeys(columns: 6, key: CGSize(width: 18, height: 26), spacing: 5)
                    }
                    .padding(.horizontal, 18)
                case .small:
                    VStack(alignment: .leading, spacing: 0) {
                        titleBlock
                        Spacer(minLength: 8)
                        PlayKeys(columns: 4, key: CGSize(width: 22, height: 26), spacing: 5)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(14)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)Play your library")
        .accessibilityHint("Every video is a key")
        .accessibilityAddTraits(.isButton)
    }
}
