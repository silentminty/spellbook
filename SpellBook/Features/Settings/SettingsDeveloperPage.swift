import SwiftUI

/// Tools for working on the app.
struct SettingsDeveloperPage: View {
    let close: () -> Void
    @Environment(Router.self) private var router
    @AppStorage("dev.unlocked") private var devUnlocked = false

    var body: some View {
        VStack(spacing: 18) {
            if !SpellID.shelved.contains(.play) {
                GoldButton("Echoes sounds", outlined: true) { router.push(.echoesSounds) }
            }
            GoldButton("Daydream test", outlined: true) { router.push(.daydreamStats) }
            Button("Hide Developer") {
                devUnlocked = false
                close()
            }
            .font(.footnote).foregroundStyle(Tokens.textSecondary).frame(minHeight: Tokens.tapTarget)
        }
    }
}
