import SwiftUI

/// Versions, the server, trusted certificates and the image cache. Seven taps on the Immich version unlock Developer.
struct SettingsSmallPrintPage: View {
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @AppStorage("dev.unlocked") private var devUnlocked = false
    @State private var versionTaps = 0
    @State private var pins: [String: String] = TrustStore.shared.allPins
    @State private var cacheCleared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 0) {
                row("SpellBook", app.appVersion)
                if !session.isSample {
                    Button {
                        versionTaps += 1
                        if versionTaps >= 7 { devUnlocked = true; Haptics.success() }
                    } label: {
                        row("Immich", session.version?.display ?? "—")
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    row("Server", session.serverURL.absoluteString)
                    row("Signed in as", session.user.map { "\($0.name) · \($0.email)" } ?? "—")
                }
            }
            if session.isSample {
                SettingsCaption(
                    "You're looking at photos that come with SpellBook. Favorite and delete as you like: they are all back the next time you open the app. Leave them to connect to your own Immich server."
                )
            } else {
                if session.serverURL.scheme == "http" {
                    Label("This connection isn't encrypted.", systemImage: "lock.open.fill").font(.footnote)
                        .foregroundStyle(Color(hex: 0xFFD60A))
                }
                certificates
            }
            SettingsButton(cacheCleared ? "Image cache cleared" : "Clear image cache") {
                Task {
                    await session.pipeline.clearAll()
                    await TripMapArt.shared.clear()
                    cacheCleared = true
                }
            }
            SettingsCaption("SpellBook is an independent app, not affiliated with Immich or FUTO.")
        }
    }

    private var certificates: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Trusted certificates").font(.headline).accessibilityAddTraits(.isHeader)
            if pins.isEmpty {
                Text("No self-signed certificates trusted.").font(.footnote).foregroundStyle(Tokens.textSecondary)
            }
            ForEach(pins.keys.sorted(), id: \.self) { host in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(host).font(.subheadline.weight(.semibold))
                        Text(pins[host] ?? "").font(.caption2.monospaced()).foregroundStyle(Tokens.textTertiary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Button("Remove", role: .destructive) {
                        TrustStore.shared.remove(host: host)
                        pins = TrustStore.shared.allPins
                    }
                    .frame(minHeight: Tokens.tapTarget)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).font(.subheadline).foregroundStyle(Tokens.textSecondary)
            Spacer(minLength: 0)
            Text(value).font(.subheadline.weight(.medium)).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 8)
        .frame(minHeight: Tokens.tapTarget)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(hex: 0xE8B65C).opacity(0.5)).frame(height: 1.5)
        }
        .accessibilityElement(children: .combine)
    }
}
